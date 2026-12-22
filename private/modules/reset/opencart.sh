#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset opencart##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
# 5 to 20 characters for OpenCart
PASSWD=$(pwgen -s 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/opencart
M=/usr/local/modules/opencart

mysql --defaults-file=/disk/admin/modules/mysql/conf.txt << EOF2
DROP DATABASE IF EXISTS opencartDB;
CREATE DATABASE opencartDB CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci;
DROP USER IF EXISTS 'opencartUser'@'localhost';
CREATE USER 'opencartUser'@'localhost' IDENTIFIED BY '${DBPASS}';
GRANT ALL PRIVILEGES ON opencartDB.* TO 'opencartUser'@'localhost';
FLUSH PRIVILEGES;
EOF2

rm -rf $D
mkdir -p $D
cp -a $M/storage.bak $D/storage
cp -a $M/image.bak $D/image
touch $D/config.php $D/admin-config.php
chown -R www-data:www-data $D

# The installer writes both configs (through the links of www/), then they get the storage of /disk
cd $M/install
sudo -u www-data php cli_install.php install --username admin --email "${EMAIL}" --password "${PASSWD}" \
	--http_server "https://opencart.${PRIMARY}/" --db_driver mysqli --db_hostname localhost --db_username opencartUser \
	--db_password "${DBPASS}" --db_database opencartDB --db_port 3306 --db_prefix oc_ > /tmp/reset-opencart-${DATE}.log 2>&1
grep -q "^SUCCESS" /tmp/reset-opencart-${DATE}.log || echo "opencart: install failed, see /tmp/reset-opencart-${DATE}.log"
sed -i -e "s|^define('DIR_STORAGE', .*|define('DIR_STORAGE', '${D}/storage/');|" $D/config.php $D/admin-config.php
# The admin's name instead of "John Doe", the shop of the cloud, mails through the local postfix (mail() of PHP)
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt opencartDB << EOF2
UPDATE oc_user SET firstname = 'Admin', lastname = '${CLOUDNAME}' WHERE user_id = 1;
UPDATE oc_setting SET value = '${CLOUDNAME}' WHERE \`key\` IN ('config_name', 'config_owner');
UPDATE oc_setting SET value = REPLACE(value, '"meta_title":"Your Store"', '"meta_title":"${CLOUDNAME}"') WHERE \`key\` = 'config_description';
EOF2
chmod 640 $D/config.php $D/admin-config.php

echo "{\"username\":\"admin\", \"password\":\"${PASSWD}\", \"email\":\"${EMAIL}\", \"dbname\":\"opencartDB\", \"dbuser\":\"opencartUser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/opencart.json
chown admin:admin /disk/admin/modules/_config_/opencart.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
