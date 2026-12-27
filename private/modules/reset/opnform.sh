#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset opnform##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD="$(pwgen -s -c -n 15 1)-"
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/opnform
M=/usr/local/modules/opnform
PORT=8331

LOG=/tmp/reset-opnform-${DATE}.log
systemctl stop opnform.service opnformapi.service
# It wants a special character
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS opnformdb;
DROP USER IF EXISTS opnformuser;
CREATE USER opnformuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE opnformdb OWNER opnformuser;
\q
EOF2
rm -rf $D
mkdir -p $D
cp -a $M/storage.bak $D/storage
cp -a $M/bootstrap/cache.bak $D/bootstrapcache
mkdir -p $D/storage/app/public $D/storage/logs $D/storage/framework/cache/data $D/storage/framework/sessions $D/storage/framework/views
SECRET=$(pwgen -s 40 1)
cat > $D/env << EOF2
APP_NAME="OpnForm"
APP_ENV=production
APP_KEY=base64:$(head -c 32 /dev/urandom | base64)
APP_DEBUG=false
APP_URL=https://opnform.${PRIMARY}
FRONT_URL=https://opnform.${PRIMARY}
FRONT_API_SECRET=${SECRET}
SELF_HOSTED=true
LOG_CHANNEL=stack
LOG_LEVEL=warning
DB_CONNECTION=pgsql
DB_HOST=127.0.0.1
DB_PORT=5432
DB_DATABASE=opnformdb
DB_USERNAME=opnformuser
DB_PASSWORD=${DBPASS}
FILESYSTEM_DRIVER=local
FILESYSTEM_DISK=local
BROADCAST_CONNECTION=log
CACHE_STORE=file
QUEUE_CONNECTION=sync
SESSION_DRIVER=file
SESSION_LIFETIME=1440
MAIL_MAILER=smtp
MAIL_HOST=smtp.${PRIMARY}
MAIL_PORT=25
MAIL_FROM_ADDRESS=opnform@${PRIMARY}
MAIL_FROM_NAME="OpnForm"
JWT_TTL=10080
JWT_SECRET=$(pwgen -s 48 1)
JWT_SKIP_IP_UA_VALIDATION=true
TRUSTED_PROXIES=127.0.0.1
ADMIN_EMAILS=${EMAIL}
EOF2
cat > $D/clientenv << EOF2
NODE_ENV=production
HOST=127.0.0.1
PORT=8321
NUXT_PUBLIC_APP_URL=/
NUXT_PUBLIC_API_BASE=/api
NUXT_PRIVATE_API_BASE=http://127.0.0.1:${PORT}
NUXT_PUBLIC_ENV=production
NUXT_API_SECRET=${SECRET}
EOF2
chmod 640 $D/env
chown -R www-data:www-data $D
cd $M
sudo -u www-data php artisan package:discover > ${LOG} 2>&1
sudo -u www-data php artisan migrate --force >> ${LOG} 2>&1
systemctl reset-failed opnformapi.service 2> /dev/null
systemctl start opnformapi.service
systemctl enable opnformapi.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/ | grep -qE "200|302|404" && break
	[ $I -eq 120 ] && echo "opnform: no answer on ${PORT}"
	sleep 1
done
# The first account is the admin, no more registration after it (self hosted)
jq -n --arg n "${CLOUDNAME}" --arg e "${EMAIL}" --arg p "${PASSWD}" '{name:$n, email:$e, password:$p, password_confirmation:$p, hear_about_us:"other", agree_terms:true}' | \
	curl -s -H "Content-Type: application/json" -H "Accept: application/json" -d @- http://127.0.0.1:${PORT}/register >> ${LOG}
[ "$(su postgres -c "psql -tA opnformdb -c 'SELECT COUNT(*) FROM users'")" = "1" ] || echo "opnform: admin account failed, see ${LOG}"
systemctl reset-failed opnform.service 2> /dev/null
systemctl enable --now opnform.service
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"opnformdb\", \"dbuser\":\"opnformuser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/opnform.json
chown admin:admin /disk/admin/modules/_config_/opnform.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
