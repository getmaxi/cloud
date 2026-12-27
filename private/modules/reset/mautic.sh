#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset mautic##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/mautic
M=/usr/local/modules/mautic

LOG=/tmp/reset-mautic-${DATE}.log
systemctl stop mauticcron.timer
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt << EOF2
DROP DATABASE IF EXISTS mauticDB;
CREATE DATABASE mauticDB CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
DROP USER IF EXISTS 'mauticUser'@'localhost';
CREATE USER 'mauticUser'@'localhost' IDENTIFIED BY '${DBPASS}';
GRANT ALL PRIVILEGES ON mauticDB.* TO 'mauticUser'@'localhost';
FLUSH PRIVILEGES;
EOF2
rm -rf $D
mkdir -p $D
for F in config var media translations; do cp -a $M/$F.bak $D/$F; done
mkdir -p $D/media/files $D/media/images
chown -R www-data:www-data $D
cd $M
sudo -u www-data php -d memory_limit=512M bin/console mautic:install "https://mautic.${PRIMARY}" --db_driver=pdo_mysql --db_host=127.0.0.1 --db_port=3306 --db_name=mauticDB \
	--db_user=mauticUser --db_password="${DBPASS}" --admin_firstname=Admin --admin_lastname="${CLOUDNAME}" --admin_username="${CLOUDNAME}" --admin_email="${EMAIL}" --admin_password="${PASSWD}" \
	--force --no-interaction > ${LOG} 2>&1 || echo "mautic: install failed, see ${LOG}"
# Mails by the local postfix
sudo -u www-data php -r '
$file = "config/local.php";
include $file;
$parameters["mailer_dsn"] = "smtp://smtp.${PRIMARY}:25";
$parameters["mailer_from_email"] = "mautic@'${PRIMARY}'";
$parameters["trusted_proxies"] = ["127.0.0.1"];
file_put_contents($file, "<?php\n\$parameters = " . var_export($parameters, true) . ";\n");
'
sudo -u www-data php -d memory_limit=512M bin/console cache:clear >> ${LOG} 2>&1
systemctl enable --now mauticcron.timer
echo "{\"email\":\"${EMAIL}\", \"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\", \"dbname\":\"mauticDB\", \"dbuser\":\"mauticUser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/mautic.json
chown admin:admin /disk/admin/modules/_config_/mautic.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
