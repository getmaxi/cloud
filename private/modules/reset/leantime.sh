#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset leantime##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/leantime
M=/usr/local/modules/leantime

LOG=/tmp/reset-leantime-${DATE}.log
systemctl stop leantimecron.timer
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt << EOF2
DROP DATABASE IF EXISTS leantimeDB;
CREATE DATABASE leantimeDB CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
DROP USER IF EXISTS 'leantimeUser'@'localhost';
CREATE USER 'leantimeUser'@'localhost' IDENTIFIED BY '${DBPASS}';
GRANT ALL PRIVILEGES ON leantimeDB.* TO 'leantimeUser'@'localhost';
FLUSH PRIVILEGES;
EOF2
rm -rf $D
mkdir -p $D
cp -a $M/storage.bak $D/storage
cp -a $M/bootstrap/cache.bak $D/bootstrapcache
mkdir -p $D/storage/app/public $D/storage/logs $D/storage/framework/cache/data $D/storage/framework/sessions $D/storage/framework/views
mkdir -p $D/userfiles $D/publicuserfiles
cat > $D/env << EOF2
LEAN_APP_URL=https://leantime.${PRIMARY}
LEAN_DEBUG=0
LEAN_DB_HOST=127.0.0.1
LEAN_DB_PORT=3306
LEAN_DB_USER=leantimeUser
LEAN_DB_PASSWORD=${DBPASS}
LEAN_DB_DATABASE=leantimeDB
LEAN_SESSION_PASSWORD=$(pwgen -s 40 1)
LEAN_SESSION_EXPIRATION=1440
LEAN_SITENAME="${CLOUDNAME}"
LEAN_LANGUAGE=en-US
LEAN_DEFAULT_TIMEZONE=UTC
LEAN_LOG_CHANNELS=single
LEAN_ALLOW_TELEMETRY=false
LEAN_PLUGINS_READ_ONLY=true
LEAN_EMAIL_RETURN=leantime@${PRIMARY}
LEAN_EMAIL_USE_SMTP=true
LEAN_EMAIL_SMTP_HOSTS=127.0.0.1
LEAN_EMAIL_SMTP_AUTH=false
LEAN_EMAIL_SMTP_PORT=25
LEAN_EMAIL_SMTP_AUTO_TLS=false
EOF2
chmod 640 $D/env
chown -R www-data:www-data $D
cd $M
sudo -u www-data php bin/leantime db:migrate --email="${EMAIL}" --password="${PASSWD}" --company-name="${CLOUDNAME}" --first-name=Admin --last-name="${CLOUDNAME}" --no-interaction > ${LOG} 2>&1 || echo "leantime: install failed, see ${LOG}"
systemctl enable --now leantimecron.timer
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"leantimeDB\", \"dbuser\":\"leantimeUser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/leantime.json
chown admin:admin /disk/admin/modules/_config_/leantime.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
