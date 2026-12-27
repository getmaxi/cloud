#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset linkwarden##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
AITOKEN="linkwarden.$(pwgen -s 32 1)"
D=/disk/admin/modules/linkwarden
M=/usr/local/modules/linkwarden
PORT=8334

systemctl stop linkwarden.service linkwardenworker.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS linkwardendb;
DROP USER IF EXISTS linkwardenuser;
CREATE USER linkwardenuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE linkwardendb OWNER linkwardenuser;
\q
EOF2
rm -rf $D
mkdir -p $D/data $D/cache
cat > $D/env << EOF2
NODE_ENV=production
HOME=$D
AUTH_URL=https://linkwarden.${PRIMARY}
AUTH_SECRET=$(pwgen -s 48 1)
NEXTAUTH_URL=https://linkwarden.${PRIMARY}/api/v1/auth
NEXTAUTH_SECRET=$(pwgen -s 48 1)
DATABASE_URL=postgresql://linkwardenuser:${DBPASS}@127.0.0.1:5432/linkwardendb
# Taken from its own folder, even with a /
STORAGE_FOLDER=../../../../disk/admin/modules/linkwarden/data
NEXT_PUBLIC_CREDENTIALS_ENABLED=true
PLAYWRIGHT_LAUNCH_OPTIONS_EXECUTABLE_PATH=/usr/bin/chromium
MAX_WORKERS=1
PATH=$M/monolith/bin:/usr/local/bin:/usr/bin:/bin
CUSTOM_OPENAI_NAME=mAxI
CUSTOM_OPENAI_BASE_URL=http://127.0.0.1:8093/v1
OPENAI_API_KEY=${AITOKEN}
OPENAI_MODEL=_chat_
EOF2
chmod 600 $D/env
chown -R admin:admin $D
su admin -c "cd $M/packages/prisma && set -a && . $D/env && npx prisma migrate deploy" > $D/install.log 2>&1 || echo "linkwarden: migration failed, see $D/install.log"
systemctl reset-failed linkwarden.service 2> /dev/null
systemctl start linkwarden.service
systemctl enable linkwarden.service
for I in $(seq 90); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/login | grep -qE "200" && break
	[ $I -eq 90 ] && echo "linkwarden: no answer on ${PORT}"
	sleep 1
done
# The first user is the admin, then the registration is closed
jq -n --arg n "${CLOUDNAME}" --arg p "${PASSWD}" '{name:$n, username:$n, password:$p}' | \
	curl -sf -o /dev/null -H "Content-Type: application/json" -d @- http://127.0.0.1:${PORT}/api/v1/users || echo "linkwarden: admin account failed"
echo "NEXT_PUBLIC_DISABLE_REGISTRATION=true" >> $D/env
systemctl restart linkwarden.service
systemctl reset-failed linkwardenworker.service 2> /dev/null
systemctl enable --now linkwardenworker.service
echo "{\"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\", \"dbname\":\"linkwardendb\", \"dbuser\":\"linkwardenuser\", \"dbpass\":\"${DBPASS}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/linkwarden.json
chown admin:admin /disk/admin/modules/_config_/linkwarden.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
