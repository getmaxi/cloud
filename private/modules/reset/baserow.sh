#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset baserow##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/baserow
M=/usr/local/modules/baserow
PORT=8390
PORTWEB=8391
SERVICES="baserow baserowworker baserowbeat baserowweb"

systemctl stop $SERVICES
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS baserowdb;
DROP USER IF EXISTS baserowuser;
CREATE USER baserowuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE baserowdb OWNER baserowuser;
\q
EOF2
redis-cli -n 36 flushdb > /dev/null
rm -rf $D
mkdir -p $D/media $D/plugins
cat > $D/env << EOF2
HOME=$D
DJANGO_SETTINGS_MODULE=baserow.config.settings.base
PYTHONPATH=$M/backend/src:$M/premium/backend/src:$M/enterprise/backend/src
PYTHONUNBUFFERED=1
LC_ALL=C.UTF-8
SECRET_KEY=$(pwgen -s 50 1)
BASEROW_JWT_SIGNING_KEY=$(pwgen -s 50 1)
DATABASE_HOST=127.0.0.1
DATABASE_PORT=5432
DATABASE_NAME=baserowdb
DATABASE_USER=baserowuser
DATABASE_PASSWORD=${DBPASS}
REDIS_URL=redis://127.0.0.1:6379/36
BASEROW_PUBLIC_URL=https://baserow.${PRIMARY}
PUBLIC_BACKEND_URL=https://baserow.${PRIMARY}
PUBLIC_WEB_FRONTEND_URL=https://baserow.${PRIMARY}
PRIVATE_BACKEND_URL=http://127.0.0.1:${PORT}
PRIVATE_WEB_FRONTEND_URL=http://127.0.0.1:${PORTWEB}
BASEROW_ENABLE_SECURE_PROXY_SSL_HEADER=true
BASEROW_PLUGIN_DIR=$D/plugins
BASEROW_TRIGGER_SYNC_TEMPLATES_AFTER_MIGRATION=false
BASEROW_AMOUNT_OF_WORKERS=1
MEDIA_ROOT=$D/media
MEDIA_URL=https://baserow.${PRIMARY}/media/
EMAIL_SMTP=true
EMAIL_SMTP_HOST=127.0.0.1
EMAIL_SMTP_PORT=25
FROM_EMAIL=baserow@${PRIMARY}
EOF2
chmod 600 $D/env
chown -R admin:admin $D
# About 5 minutes. No sudo: it removes PYTHONPATH
(cd $M/backend && set -a && . $D/env && runuser -u admin -- .venv/bin/python src/baserow/manage.py migrate > $D/migrate.log 2>&1) || echo "baserow: migration failed, see $D/migrate.log"
chown admin:admin $D/migrate.log
systemctl reset-failed $SERVICES 2> /dev/null
systemctl start $SERVICES
systemctl enable $SERVICES
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" -H "Host: baserow.${PRIMARY}" http://127.0.0.1:${PORT}/api/_health/ | grep -qE "200" && \
		curl -s -o /dev/null -w "%{http_code}" -H "Host: baserow.${PRIMARY}" http://127.0.0.1:${PORTWEB}/login | grep -qE "200|302" && break
	[ $I -eq 120 ] && echo "baserow: no answer on ${PORT} or ${PORTWEB}"
	sleep 1
done
# The first account is the administrator, then the registration is closed. No header of an empty token: refused
api() {
	curl -s -X $1 -H "Host: baserow.${PRIMARY}" -H "Content-Type: application/json" ${TOKEN:+-H "Authorization: JWT $TOKEN"} -d @- http://127.0.0.1:${PORT}/api/$2
}
TOKEN=$(jq -n --arg n "${CLOUDNAME}" --arg e "${EMAIL}" --arg p "${PASSWD}" '{name:$n, email:$e, password:$p, language:"en", authenticate:true}' | api POST user/ | jq -r '.access_token // .token // empty')
echo '{"allow_new_signups":false}' | api PATCH settings/update/ | jq -e ".allow_new_signups == false" > /dev/null || echo "baserow: admin account failed"
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"baserowdb\", \"dbuser\":\"baserowuser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/baserow.json
chown admin:admin /disk/admin/modules/_config_/baserow.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
