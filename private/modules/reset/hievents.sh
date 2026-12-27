#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset hievents##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/hievents
M=/usr/local/modules/hievents
PORT=8387
SERVICES="hievents hieventsqueue hieventsscheduler"

systemctl stop $SERVICES
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS hieventsdb;
DROP USER IF EXISTS hieventsuser;
CREATE USER hieventsuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE hieventsdb OWNER hieventsuser;
\q
EOF2
rm -rf $D
mkdir -p $D
cp -a $M/storage.bak $D/storage
cp -a $M/bootstrap/cache.bak $D/bootstrapcache
mkdir -p $D/storage/app/public $D/storage/framework/cache $D/storage/framework/sessions $D/storage/framework/views $D/storage/logs
cat > $D/env << EOF2
APP_NAME=Hi.Events
APP_ENV=production
APP_KEY=base64:$(openssl rand -base64 32)
APP_DEBUG=false
APP_URL=https://hievents.${PRIMARY}/api
APP_FRONTEND_URL=https://hievents.${PRIMARY}
APP_CDN_URL=https://hievents.${PRIMARY}/storage
APP_SAAS_MODE_ENABLED=false
APP_TRUSTED_PROXIES=127.0.0.1
APP_PLATFORM_SUPPORT_EMAIL=${EMAIL}
LOG_CHANNEL=single
LOG_LEVEL=warning
DB_CONNECTION=pgsql
DB_HOST=127.0.0.1
DB_PORT=5432
DB_DATABASE=hieventsdb
DB_USERNAME=hieventsuser
DB_PASSWORD=${DBPASS}
BROADCAST_DRIVER=log
CACHE_DRIVER=file
FILESYSTEM_PUBLIC_DISK=public
FILESYSTEM_PRIVATE_DISK=local
QUEUE_CONNECTION=redis
REDIS_HOST=127.0.0.1
REDIS_DB=34
SESSION_DRIVER=file
MAIL_MAILER=smtp
MAIL_HOST=127.0.0.1
MAIL_PORT=25
MAIL_ENCRYPTION=null
MAIL_AUTO_TLS=false
MAIL_FROM_ADDRESS=hievents@${PRIMARY}
MAIL_FROM_NAME=Hi.Events
JWT_SECRET=$(pwgen -s 64 1)
JWT_ALGO=HS256
EOF2
# The pages are rendered by node, which calls the API through the local port of the module
cat > $D/envweb << EOF2
NODE_ENV=production
NODE_PORT=${PORT}
VITE_FRONTEND_URL=https://hievents.${PRIMARY}
VITE_API_URL_CLIENT=https://hievents.${PRIMARY}/api
VITE_API_URL_SERVER=http://127.0.0.1:9625/api
VITE_STRIPE_PUBLISHABLE_KEY=
EOF2
chown -R www-data:admin $D
chmod 640 $D/env $D/envweb
cd $M || exit 1
sudo -u www-data php artisan migrate --force > $D/migrate.log 2>&1 || echo "hievents: migration failed, see $D/migrate.log"
# The first account, by the API on a temporary server (Apache doesn't serve the module before the end of its reset)
sudo -u www-data php -S 127.0.0.1:8389 -t public public/index.php > /dev/null 2>&1 &
PHPPID=$!
for I in $(seq 20); do
	curl -s -o /dev/null http://127.0.0.1:8389/ && break
	sleep 1
done
jq -n --arg n "${CLOUDNAME}" --arg e "${EMAIL}" --arg p "${PASSWD}" '{first_name:$n, last_name:"Admin", email:$e, password:$p, password_confirmation:$p, timezone:"UTC", currency_code:"USD", locale:"en"}' | \
	curl -s -o $D/register.log -w "%{http_code}" -H "Accept: application/json" -H "Content-Type: application/json" -d @- http://127.0.0.1:8389/auth/register | grep -qE "20." && rm -f $D/register.log || echo "hievents: admin account failed, see $D/register.log"
kill $PHPPID
su postgres -c "psql -q -d hieventsdb" << EOF2
UPDATE users SET email_verified_at = NOW() WHERE email = '${EMAIL}';
UPDATE accounts SET account_verified_at = NOW();
EOF2
echo "APP_DISABLE_REGISTRATION=true" >> $D/env
systemctl reset-failed $SERVICES 2> /dev/null
systemctl start $SERVICES
systemctl enable $SERVICES
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/auth/login | grep -qE "200" && break
	[ $I -eq 60 ] && echo "hievents: no answer on ${PORT}"
	sleep 1
done
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"hieventsdb\", \"dbuser\":\"hieventsuser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/hievents.json
chown admin:admin /disk/admin/modules/_config_/hievents.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
