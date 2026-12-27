#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset spliit##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
DBPASS=$(pwgen -s 16 1)
AITOKEN="spliit.$(pwgen -s 32 1)"
D=/disk/admin/modules/spliit
M=/usr/local/modules/spliit
PORT=8335

systemctl stop spliit.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS spliitdb;
DROP USER IF EXISTS spliituser;
CREATE USER spliituser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE spliitdb OWNER spliituser;
\q
EOF2
rm -rf $D
mkdir -p $D/cache
cat > $D/env << EOF2
NODE_ENV=production
POSTGRES_PRISMA_URL=postgresql://spliituser:${DBPASS}@127.0.0.1:5432/spliitdb
POSTGRES_URL_NON_POOLING=postgresql://spliituser:${DBPASS}@127.0.0.1:5432/spliitdb
BASE_URL=https://spliit.${PRIMARY}
DEFAULT_CURRENCY_CODE=USD
ENABLE_CATEGORY_EXTRACT=true
OPENAI_BASE_URL=http://127.0.0.1:8093/v1
OPENAI_API_KEY=${AITOKEN}
OPENAI_MODEL_CATEGORY_EXTRACT=_chat_
EOF2
chmod 600 $D/env
chown -R admin:admin $D
su admin -c "cd $M && set -a && . $D/env && npx prisma migrate deploy" > $D/install.log 2>&1 || echo "spliit: migration failed, see $D/install.log"
systemctl reset-failed spliit.service 2> /dev/null
systemctl start spliit.service
systemctl enable spliit.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/ | grep -qE "200|307" && break
	[ $I -eq 60 ] && echo "spliit: no answer on ${PORT}"
	sleep 1
done
echo "{\"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/spliit.json
chown admin:admin /disk/admin/modules/_config_/spliit.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
