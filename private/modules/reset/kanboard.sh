#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset kanboard##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/kanboard
M=/usr/local/modules/kanboard

systemctl stop kanboardcron.timer
rm -rf $D
mkdir -p $D
[ -d $M/data.bak ] && cp -a $M/data.bak $D/data
mkdir -p $D/data/files $D/data/cache
cat > $D/config.php << EOF2
<?php
define('DB_DRIVER', 'sqlite');
define('ENABLE_URL_REWRITE', false);
define('PLUGIN_INSTALLER', false);
define('LOG_DRIVER', 'syslog');
define('MAIL_CONFIGURATION', false);
define('MAIL_FROM', 'kanboard@${PRIMARY}');
define('MAIL_TRANSPORT', 'smtp');
define('MAIL_SMTP_HOSTNAME', '127.0.0.1');
define('MAIL_SMTP_PORT', 25);
define('MAIL_SMTP_ENCRYPTION', null);
EOF2
chown -R www-data:www-data $D
chmod 640 $D/config.php
cd $M
# The migration creates the user admin, password admin
sudo -u www-data php cli db:migrate > /dev/null || echo "kanboard: install failed"
printf '%s\n' "${CLOUDNAME}" "${PASSWD}" "${EMAIL}" "https://kanboard.${PRIMARY}/" | sudo -u www-data php -r '
$db = new PDO("sqlite:/disk/admin/modules/kanboard/data/db.sqlite");
$query = $db->prepare("UPDATE users SET username = ?, password = ?, email = ? WHERE username = \"admin\"");
$query->execute([trim(fgets(STDIN)), password_hash(trim(fgets(STDIN)), PASSWORD_BCRYPT), trim(fgets(STDIN))]);
$db->prepare("INSERT OR REPLACE INTO settings (option, value) VALUES (\"application_url\", ?)")->execute([trim(fgets(STDIN))]);
exit($query->rowCount() == 1 ? 0 : 1);
' || echo "kanboard: admin account failed"
systemctl enable --now kanboardcron.timer
echo "{\"email\":\"${EMAIL}\", \"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/kanboard.json
chown admin:admin /disk/admin/modules/_config_/kanboard.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
