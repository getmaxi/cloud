#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset docmost##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/docmost
M=/usr/local/modules/docmost
PORT=8327

systemctl stop docmost.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS docmostdb;
DROP USER IF EXISTS docmostuser;
CREATE USER docmostuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE docmostdb OWNER docmostuser;
\q
EOF2
rm -rf $D
mkdir -p $D/storage
cat > $D/env << EOF2
NODE_ENV=production
APP_URL=https://docmost.${PRIMARY}
HOST=127.0.0.1
PORT=${PORT}
APP_SECRET=$(pwgen -s 48 1)
DATABASE_URL="postgresql://docmostuser:${DBPASS}@127.0.0.1:5432/docmostdb?schema=public"
REDIS_URL=redis://127.0.0.1:6379/21
STORAGE_DRIVER=local
MAIL_DRIVER=smtp
SMTP_HOST=127.0.0.1
SMTP_PORT=25
SMTP_IGNORETLS=true
MAIL_FROM_ADDRESS=docmost@${PRIMARY}
MAIL_FROM_NAME=Docmost
DISABLE_TELEMETRY=true
EOF2
mkdir $D/web
cp $M/apps/client/dist/index.orig.html $D/web/index.html
cp $M/apps/client/dist/index.orig.html $D/web/index-template.html
chmod 600 $D/env
chown -R admin:admin $D
redis-cli -n 21 flushdb > /dev/null
systemctl reset-failed docmost.service 2> /dev/null
systemctl start docmost.service
systemctl enable docmost.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/api/health | grep -qE "200" && break
	[ $I -eq 60 ] && echo "docmost: no answer on ${PORT}"
	sleep 1
done
# The setup wizard: the admin and the workspace
jq -n --arg n "${CLOUDNAME}" --arg e "${EMAIL}" --arg p "${PASSWD}" '{name:$n, email:$e, password:$p, workspaceName:$n}' | \
	curl -sf -o /dev/null -H "Content-Type: application/json" -d @- http://127.0.0.1:${PORT}/api/auth/setup || echo "docmost: admin account failed"
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"docmostdb\", \"dbuser\":\"docmostuser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/docmost.json
chown admin:admin /disk/admin/modules/_config_/docmost.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
