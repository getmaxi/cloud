#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset freescout##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/freescout
M=/usr/local/modules/freescout

LOG=/tmp/reset-freescout-${DATE}.log
systemctl stop freescoutcron.timer
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt << EOF2
DROP DATABASE IF EXISTS freescoutDB;
CREATE DATABASE freescoutDB CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
DROP USER IF EXISTS 'freescoutUser'@'localhost';
CREATE USER 'freescoutUser'@'localhost' IDENTIFIED BY '${DBPASS}';
GRANT ALL PRIVILEGES ON freescoutDB.* TO 'freescoutUser'@'localhost';
FLUSH PRIVILEGES;
EOF2
rm -rf $D
mkdir -p $D
cp -a $M/storage.bak $D/storage
cp -a $M/bootstrap/cache.bak $D/bootstrapcache
mkdir -p $D/builds $D/modules $D/publicmodules
cp -a $M/public/js/builds.bak $D/builds/js
cp -a $M/public/css/builds.bak $D/builds/css
mkdir -p $D/storage/app/public $D/storage/logs $D/storage/framework/cache/data $D/storage/framework/sessions $D/storage/framework/views
cat > $D/env << EOF2
APP_ENV=production
APP_KEY=base64:$(head -c 32 /dev/urandom | base64)
APP_DEBUG=false
APP_URL=https://freescout.${PRIMARY}
APP_DISABLE_UPDATING=true
DB_CONNECTION=mysql
DB_HOST=127.0.0.1
DB_PORT=3306
DB_DATABASE=freescoutDB
DB_USERNAME=freescoutUser
DB_PASSWORD=${DBPASS}
EOF2
chmod 640 $D/env
chown -R www-data:www-data $D
cd $M
sudo -u www-data php artisan migrate --force > ${LOG} 2>&1
sudo -u www-data php artisan freescout:create-user --role=admin --firstName=Admin --lastName="${CLOUDNAME}" --email="${EMAIL}" --password="${PASSWD}" --no-interaction >> ${LOG} 2>&1 || echo "freescout: install failed, see ${LOG}"
touch $D/storage/.installed
sudo -u www-data php artisan freescout:clear-cache >> ${LOG} 2>&1
systemctl enable --now freescoutcron.timer
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"freescoutDB\", \"dbuser\":\"freescoutUser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/freescout.json
chown admin:admin /disk/admin/modules/_config_/freescout.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
