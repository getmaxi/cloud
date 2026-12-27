#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset pixelfed##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/pixelfed
M=/usr/local/modules/pixelfed

LOG=/tmp/reset-pixelfed-${DATE}.log
systemctl stop pixelfedcron.timer
systemctl stop pixelfed.service
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt << EOF2
DROP DATABASE IF EXISTS pixelfedDB;
CREATE DATABASE pixelfedDB CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
DROP USER IF EXISTS 'pixelfedUser'@'localhost';
CREATE USER 'pixelfedUser'@'localhost' IDENTIFIED BY '${DBPASS}';
GRANT ALL PRIVILEGES ON pixelfedDB.* TO 'pixelfedUser'@'localhost';
FLUSH PRIVILEGES;
EOF2
rm -rf $D
mkdir -p $D
cp -a $M/storage.bak $D/storage
cp -a $M/bootstrap/cache.bak $D/bootstrapcache
mkdir -p $D/storage/app/public $D/storage/logs $D/storage/framework/cache/data $D/storage/framework/sessions $D/storage/framework/views
cat > $D/env << EOF2
APP_NAME="Pixelfed"
APP_ENV="production"
APP_KEY=base64:$(head -c 32 /dev/urandom | base64)
APP_DEBUG="false"
APP_LOCALE="en-US"
OPEN_REGISTRATION="false"
ENFORCE_EMAIL_VERIFICATION="false"
PF_MAX_USERS="1000"
OAUTH_ENABLED="true"
ENABLE_CONFIG_CACHE="false"
INSTANCE_DISCOVER_PUBLIC="true"
IMAGE_DRIVER="imagick"
APP_URL="https://pixelfed.${PRIMARY}"
APP_DOMAIN="pixelfed.${PRIMARY}"
ADMIN_DOMAIN="pixelfed.${PRIMARY}"
SESSION_DOMAIN="pixelfed.${PRIMARY}"
TRUST_PROXIES="*"
DB_CONNECTION="mysql"
DB_HOST="127.0.0.1"
DB_PORT="3306"
DB_DATABASE="pixelfedDB"
DB_USERNAME="pixelfedUser"
DB_PASSWORD="${DBPASS}"
REDIS_CLIENT="phpredis"
REDIS_HOST="127.0.0.1"
REDIS_PASSWORD="null"
REDIS_PORT="6379"
REDIS_DB="17"
REDIS_CACHE_DB="17"
SESSION_DRIVER="database"
CACHE_STORE="redis"
QUEUE_DRIVER="redis"
QUEUE_CONNECTION="redis"
BROADCAST_DRIVER="log"
LOG_CHANNEL="stack"
HORIZON_PREFIX="horizon-pixelfed-"
ACTIVITY_PUB="false"
MAIL_DRIVER="smtp"
MAIL_MAILER="smtp"
MAIL_HOST="smtp.${PRIMARY}"
MAIL_PORT="25"
MAIL_AUTO_TLS="false"
MAIL_FROM_ADDRESS="pixelfed@${PRIMARY}"
MAIL_FROM_NAME="Pixelfed"
EOF2
chmod 640 $D/env
chown -R www-data:www-data $D
redis-cli -n 17 flushdb > /dev/null
cd $M
sudo -u www-data php artisan package:discover > ${LOG} 2>&1
sudo -u www-data php artisan migrate --force >> ${LOG} 2>&1
sudo -u www-data php artisan import:cities >> ${LOG} 2>&1
sudo -u www-data php artisan passport:keys --force >> ${LOG} 2>&1
sudo -u www-data php artisan instance:actor >> ${LOG} 2>&1
printf 'yes\n' | sudo -u www-data php artisan user:create --name="${CLOUDNAME}" --username="${CLOUDNAME}" --email="${EMAIL}" --password="${PASSWD}" --is_admin=1 --confirm_email=1 >> ${LOG} 2>&1 || echo "pixelfed: admin account failed, see ${LOG}"
systemctl reset-failed pixelfed.service 2> /dev/null
systemctl enable --now pixelfed.service
systemctl enable --now pixelfedcron.timer
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"pixelfedDB\", \"dbuser\":\"pixelfedUser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/pixelfed.json
chown admin:admin /disk/admin/modules/_config_/pixelfed.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
