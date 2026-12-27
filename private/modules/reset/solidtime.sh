#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset solidtime##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/solidtime
M=/usr/local/modules/solidtime

LOG=/tmp/reset-solidtime-${DATE}.log
systemctl stop solidtimecron.timer
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS solidtimedb;
DROP USER IF EXISTS solidtimeuser;
CREATE USER solidtimeuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE solidtimedb OWNER solidtimeuser;
\q
EOF2
rm -rf $D
mkdir -p $D
cp -a $M/storage.bak $D/storage
cp -a $M/bootstrap/cache.bak $D/bootstrapcache
mkdir -p $D/storage/app/public $D/storage/logs $D/storage/framework/cache/data $D/storage/framework/sessions $D/storage/framework/views
cat > $D/env << EOF2
APP_NAME=solidtime
APP_ENV=production
APP_KEY=base64:$(head -c 32 /dev/urandom | base64)
APP_DEBUG=false
APP_URL=https://solidtime.${PRIMARY}
APP_FORCE_HTTPS=false
APP_ENABLE_REGISTRATION=false
TRUSTED_PROXIES="0.0.0.0/0"
SUPER_ADMINS=${EMAIL}
LOG_CHANNEL=single
LOG_LEVEL=warning
DB_CONNECTION=pgsql
DB_HOST=127.0.0.1
DB_PORT=5432
DB_DATABASE=solidtimedb
DB_USERNAME=solidtimeuser
DB_PASSWORD=${DBPASS}
BROADCAST_DRIVER=null
CACHE_DRIVER=file
QUEUE_CONNECTION=sync
SESSION_DRIVER=database
SESSION_LIFETIME=1440
MAIL_MAILER=smtp
MAIL_HOST=smtp.${PRIMARY}
MAIL_PORT=25
MAIL_FROM_ADDRESS="solidtime@${PRIMARY}"
MAIL_FROM_NAME="solidtime"
FILESYSTEM_DISK=local
PUBLIC_FILESYSTEM_DISK=public
AUDITING_ENABLED=true
TELESCOPE_ENABLED=false
EOF2
chmod 640 $D/env
chown -R www-data:www-data $D
cd $M
# The keys of the API (Passport), one line each in the env
sudo -u www-data php artisan package:discover > ${LOG} 2>&1
sudo -u www-data php artisan self-host:generate-keys 2>> ${LOG} | grep "^PASSPORT_" >> $D/env
sudo -u www-data php artisan migrate --force >> ${LOG} 2>&1
printf '%s\n' "${PASSWD}" | sudo -u www-data php artisan admin:user:create "${CLOUDNAME}" "${EMAIL}" --ask-for-password --verify-email >> ${LOG} 2>&1 || echo "solidtime: admin account failed, see ${LOG}"
su postgres -c "psql -q -d solidtimedb" << EOF2 || echo "solidtime: time zone failed"
UPDATE users SET timezone = '$(cat /etc/timezone)';
\q
EOF2
systemctl enable --now solidtimecron.timer
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"solidtimedb\", \"dbuser\":\"solidtimeuser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/solidtime.json
chown admin:admin /disk/admin/modules/_config_/solidtime.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
