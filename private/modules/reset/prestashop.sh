#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset prestashop##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/prestashop
M=/usr/local/modules/prestashop

LOG=/tmp/reset-prestashop-${DATE}.log
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt << EOF2
DROP DATABASE IF EXISTS prestashopDB;
CREATE DATABASE prestashopDB CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
DROP USER IF EXISTS 'prestashopUser'@'localhost';
CREATE USER 'prestashopUser'@'localhost' IDENTIFIED BY '${DBPASS}';
GRANT ALL PRIVILEGES ON prestashopDB.* TO 'prestashopUser'@'localhost';
FLUSH PRIVILEGES;
EOF2
rm -rf $D
mkdir -p $D
# The shop writes in its own folder (modules, themes, translations, images): it runs from a copy on /disk
cp -a $M $D/www
cd $D/www
rm -rf tests docs docker-compose* var/cache/*
mkdir -p var/cache var/logs
chown -R www-data:www-data $D
sudo -u www-data php -d memory_limit=512M install-dev/index_cli.php --domain="prestashop.${PRIMARY}" --db_server=127.0.0.1 --db_name=prestashopDB --db_user=prestashopUser --db_password="${DBPASS}" --db_create=0 --db_clear=1 \
	--name="${CLOUDNAME}" --country=us --firstname=Admin --lastname=Admin --email="${EMAIL}" --password="${PASSWD}" --ssl=1 --rewrite=1 --fixtures=0 --newsletter=0 --send_email=0 > ${LOG} 2>&1 || echo "prestashop: install failed, see ${LOG}"
# PrestaShop closes its administration while the installer is there or the folder has the default name
rm -rf install-dev
mv admin-dev admin-maxi
sed -i "s/define('_PS_MODE_DEV_', true)/define('_PS_MODE_DEV_', false)/" config/defines.inc.php
rm -rf var/cache/*
chown -R www-data:www-data $D
# The first page of the administration compiles it: 20 s and more than the 128 MB of PHP
sudo -u www-data php -d memory_limit=512M bin/console cache:warmup --env=prod --app-id=admin >> ${LOG} 2>&1 || echo "prestashop: cache failed, see ${LOG}"
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"prestashopDB\", \"dbuser\":\"prestashopUser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/prestashop.json
chown admin:admin /disk/admin/modules/_config_/prestashop.json

exit 0
