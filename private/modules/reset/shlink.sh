#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset shlink##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/shlink
M=/usr/local/modules/shlink

LOG=/tmp/reset-shlink-${DATE}.log
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt << EOF2
DROP DATABASE IF EXISTS shlinkDB;
CREATE DATABASE shlinkDB CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
DROP USER IF EXISTS 'shlinkUser'@'localhost';
CREATE USER 'shlinkUser'@'localhost' IDENTIFIED BY '${DBPASS}';
GRANT ALL PRIVILEGES ON shlinkDB.* TO 'shlinkUser'@'localhost';
FLUSH PRIVILEGES;
EOF2
rm -rf $D
mkdir -p $D
cp -a $M/data.bak $D/data
APIKEY=$(pwgen -s 32 1)
# The short urls are https://shlink.<cloud>/<code>, the API (/rest) needs the key. The web client has it, for the admin only (Apache
# config of the json)
cat > $D/params.php << EOF2
<?php
return [
	"DEFAULT_DOMAIN" => "shlink.${PRIMARY}",
	"IS_HTTPS_ENABLED" => true,
	"DB_DRIVER" => "maria",
	"DB_HOST" => "127.0.0.1",
	"DB_PORT" => "3306",
	"DB_NAME" => "shlinkDB",
	"DB_USER" => "shlinkUser",
	"DB_PASSWORD" => "${DBPASS}",
	"TIMEZONE" => "UTC",
];
EOF2
echo "[{\"id\":\"maxi\", \"name\":\"mAxI\", \"url\":\"https://shlink.${PRIMARY}\", \"apiKey\":\"${APIKEY}\"}]" > $D/servers.json
chown -R www-data:www-data $D
chmod 640 $D/params.php $D/servers.json
cd $M
sudo -u www-data php vendor/bin/shlink-installer init --initial-api-key="${APIKEY}" --skip-download-geolite --no-interaction > ${LOG} 2>&1 || echo "shlink: install failed, see ${LOG}"
echo "{\"apikey\":\"${APIKEY}\", \"dbname\":\"shlinkDB\", \"dbuser\":\"shlinkUser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/shlink.json
chown admin:admin /disk/admin/modules/_config_/shlink.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
