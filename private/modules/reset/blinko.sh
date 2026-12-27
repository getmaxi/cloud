#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset blinko##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
AITOKEN="blinko.$(pwgen -s 32 1)"
D=/disk/admin/modules/blinko
M=/usr/local/modules/blinko
PORT=8342

systemctl stop blinko.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS blinkodb;
DROP USER IF EXISTS blinkouser;
CREATE USER blinkouser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE blinkodb OWNER blinkouser;
\q
EOF2
su postgres -c "psql -q -d blinkodb" << EOF2
CREATE EXTENSION IF NOT EXISTS vector;
EOF2
rm -rf $D
mkdir -p $D/.blinko/files $D/.blinko/pgdump $D/backup
# Pictures of the welcome notes
cp $M/prisma/seedfiles/* $D/.blinko/files/
cat > $D/env << EOF2
NODE_ENV=production
HOME=$D
# Not found from its working directory, on /disk
PRISMA_QUERY_ENGINE_LIBRARY=$M/node_modules/.prisma/client/libquery_engine-linux-arm64-openssl-3.0.x.so.node
HOST=127.0.0.1
PORT=${PORT}
NEXTAUTH_URL=https://blinko.${PRIMARY}
NEXT_PUBLIC_BASE_URL=https://blinko.${PRIMARY}
NEXTAUTH_SECRET=$(pwgen -s 48 1)
DATABASE_URL=postgresql://blinkouser:${DBPASS}@127.0.0.1:5432/blinkodb
EOF2
chmod 600 $D/env
chown -R admin:admin $D
su admin -c "cd $M && set -a && . $D/env && node_modules/.bin/prisma migrate deploy --schema prisma/schema.prisma && node dist/seed.js" > $D/install.log 2>&1 || echo "blinko: migration failed, see $D/install.log"
systemctl reset-failed blinko.service 2> /dev/null
systemctl start blinko.service
systemctl enable blinko.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/signin | grep -qE "200" && break
	[ $I -eq 60 ] && echo "blinko: no answer on ${PORT}"
	sleep 1
done
# The first account is the admin and closes the registration
jq -n --arg n "${CLOUDNAME}" --arg p "${PASSWD}" '{name:$n, password:$p}' | \
	curl -s -o $D/signup.log -w '%{http_code}' -H "Content-Type: application/json" -d @- http://127.0.0.1:${PORT}/api/v1/user/register | grep -q 200 || echo "blinko: admin account failed, see $D/signup.log"
su postgres -c "psql -q -v ON_ERROR_STOP=1 -d blinkodb" << EOF2 || echo "blinko: AI provider failed"
WITH p AS (
	INSERT INTO "aiProviders" (title, provider, "baseURL", "apiKey", "updatedAt") VALUES ('mAxI', 'openai', 'http://127.0.0.1:8093/v1', '${AITOKEN}', now()) RETURNING id
), m AS (
	INSERT INTO "aiModels" ("providerId", title, "modelKey", capabilities, "updatedAt") SELECT id, 'mAxI', '_chat_', '{"inference":true}', now() FROM p RETURNING id
)
INSERT INTO config (key, config) SELECT 'mainModelId', json_build_object('type', 'number', 'value', id) FROM m;
EOF2
echo "{\"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\", \"dbname\":\"blinkodb\", \"dbuser\":\"blinkouser\", \"dbpass\":\"${DBPASS}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/blinko.json
chown admin:admin /disk/admin/modules/_config_/blinko.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
