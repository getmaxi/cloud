#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset pnlcs##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/pnlcs
M=/usr/local/modules/pnlcs

systemctl stop pnlcscron.timer
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt << EOF2
DROP DATABASE IF EXISTS pnlcsDB;
CREATE DATABASE pnlcsDB CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
DROP USER IF EXISTS 'pnlcsUser'@'localhost';
CREATE USER 'pnlcsUser'@'localhost' IDENTIFIED BY '${DBPASS}';
GRANT ALL PRIVILEGES ON pnlcsDB.* TO 'pnlcsUser'@'localhost';
FLUSH PRIVILEGES;
EOF2

rm -rf $D
mkdir -p $D
cp -a $M/storage.bak $D/storage
cp -a $M/bootstrap/cache.bak $D/bootstrapcache
mkdir -p $D/storage/app/public
# Mails through the local postfix (the SMTP settings of the admin pages can replace it)
cat > $D/env << EOF2
APP_NAME="${CLOUDNAME}"
APP_ENV=production
APP_KEY=base64:$(head -c 32 /dev/urandom | base64)
APP_DEBUG=false
APP_URL=https://pnlcs.${PRIMARY}
APP_LOCALE=en
APP_FALLBACK_LOCALE=en
APP_MAINTENANCE_DRIVER=file
LOG_CHANNEL=stack
LOG_STACK=daily
LOG_LEVEL=warning
DB_CONNECTION=mysql
DB_HOST=127.0.0.1
DB_PORT=3306
DB_DATABASE=pnlcsDB
DB_USERNAME=pnlcsUser
DB_PASSWORD=${DBPASS}
SESSION_DRIVER=file
SESSION_LIFETIME=120
CACHE_STORE=file
QUEUE_CONNECTION=database
FILESYSTEM_DISK=local
BROADCAST_CONNECTION=log
MAIL_MAILER=smtp
MAIL_SCHEME=smtp
MAIL_HOST=127.0.0.1
MAIL_PORT=25
MAIL_FROM_ADDRESS="pnlcs@${PRIMARY}"
MAIL_FROM_NAME="${CLOUDNAME}"
EOF2
chown -R www-data:www-data $D
chmod 640 $D/env

# Headless installation as the README: migrations, then the seeder makes the admin with our password (the install wizard then
# stays closed)
cd $M
sudo -u www-data php artisan migrate --force > /tmp/reset-pnlcs-${DATE}.log 2>&1
sudo -u www-data PNLCS_ADMIN_PASSWORD="${PASSWD}" php artisan db:seed --force >> /tmp/reset-pnlcs-${DATE}.log 2>&1 || echo "pnlcs: seed failed, see /tmp/reset-pnlcs-${DATE}.log"
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt pnlcsDB << EOF2
UPDATE admins SET email = '${EMAIL}', first_name = 'Admin', last_name = '${CLOUDNAME}' WHERE username = 'admin';
UPDATE settings SET value = '${CLOUDNAME}' WHERE setting = 'CompanyName';
EOF2
sudo -u www-data php artisan optimize >> /tmp/reset-pnlcs-${DATE}.log 2>&1
systemctl enable --now pnlcscron.timer

echo "{\"username\":\"admin\", \"password\":\"${PASSWD}\", \"email\":\"${EMAIL}\", \"dbname\":\"pnlcsDB\", \"dbuser\":\"pnlcsUser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/pnlcs.json
chown admin:admin /disk/admin/modules/_config_/pnlcs.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
