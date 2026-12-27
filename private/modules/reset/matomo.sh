#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset matomo##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/matomo
M=/usr/local/modules/matomo

LOG=/tmp/reset-matomo-${DATE}.log
systemctl stop matomocron.timer
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt << EOF2
DROP DATABASE IF EXISTS matomoDB;
CREATE DATABASE matomoDB CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
DROP USER IF EXISTS 'matomoUser'@'localhost';
CREATE USER 'matomoUser'@'localhost' IDENTIFIED BY '${DBPASS}';
GRANT ALL PRIVILEGES ON matomoDB.* TO 'matomoUser'@'localhost';
FLUSH PRIVILEGES;
EOF2
rm -rf $D
mkdir -p $D/tmp
cp -a $M/config.bak $D/config
cat > $D/config/config.ini.php << EOF2
; <?php exit; ?> DO NOT REMOVE THIS LINE
[database]
host = "127.0.0.1"
username = "matomoUser"
password = "${DBPASS}"
dbname = "matomoDB"
tables_prefix = "matomo_"
charset = "utf8mb4"
adapter = "PDO\MYSQL"

[General]
salt = "$(openssl rand -hex 16)"
trusted_hosts[] = "matomo.${PRIMARY}"
proxy_client_headers[] = "HTTP_X_FORWARDED_FOR"
enable_browser_archiving_triggering = 0
enable_auto_update = 0
noreply_email_address = "matomo@${PRIMARY}"

[mail]
transport = "smtp"
port = 25
host = "127.0.0.1"
EOF2
chown -R www-data:www-data $D
chmod 640 $D/config/config.ini.php
# The installation wizard done here: tables, plugins, super user, a first website
cd $M
printf '%s\n' "${CLOUDNAME}" "${EMAIL}" "${PASSWD}" "https://${PRIMARY}" | sudo -u www-data php -r '
define("PIWIK_DOCUMENT_ROOT", getcwd());
define("PIWIK_INCLUDE_PATH", getcwd());
define("PIWIK_ENABLE_DISPATCH", false);
define("PIWIK_ENABLE_SESSION_START", false);
$_SERVER["HTTP_HOST"] = "localhost";
require "core/bootstrap.php";
$login = trim(fgets(STDIN));
$email = trim(fgets(STDIN));
$password = trim(fgets(STDIN));
$url = trim(fgets(STDIN));
$environment = new Piwik\Application\Environment(null);
$environment->init();
Piwik\Db::createDatabaseObject();
Piwik\DbHelper::createTables();
Piwik\DbHelper::createAnonymousUser();
Piwik\DbHelper::recordInstallVersion();
$updater = new Piwik\Updater();
Piwik\Updater::recordComponentSuccessfullyUpdated("core", Piwik\Version::VERSION);
$plugins = Piwik\Plugin\Manager::getInstance();
$plugins->loadActivatedPlugins();
$plugins->installLoadedPlugins();
Piwik\Access::doAsSuperUser(function () use ($login, $email, $password, $url) {
	Piwik\Plugins\UsersManager\API::getInstance()->addUser($login, $password, $email);
	(new Piwik\Plugins\UsersManager\UserUpdater())->setSuperUserAccessWithoutCurrentPassword($login, true);
	Piwik\Plugins\SitesManager\API::getInstance()->addSite("My website", [$url]);
});
echo "Admin " . $login . "\n";
' > ${LOG} 2>&1
grep -q "^Admin " ${LOG} || echo "matomo: install failed, see ${LOG}"
sudo -u www-data php console core:update --yes >> ${LOG} 2>&1
systemctl enable --now matomocron.timer
echo "{\"email\":\"${EMAIL}\", \"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\", \"dbname\":\"matomoDB\", \"dbuser\":\"matomoUser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/matomo.json
chown admin:admin /disk/admin/modules/_config_/matomo.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
