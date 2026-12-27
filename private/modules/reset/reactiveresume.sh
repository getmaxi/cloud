#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset reactiveresume##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
AITOKEN="reactiveresume.$(pwgen -s 32 1)"
D=/disk/admin/modules/reactiveresume
PORT=8337

systemctl stop reactiveresume.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS reactiveresumedb;
DROP USER IF EXISTS reactiveresumeuser;
CREATE USER reactiveresumeuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE reactiveresumedb OWNER reactiveresumeuser;
\q
EOF2
rm -rf $D
mkdir -p $D/data
cat > $D/env << EOF2
NODE_ENV=production
HOST=127.0.0.1
PORT=${PORT}
APP_URL=https://reactiveresume.${PRIMARY}
DATABASE_URL=postgresql://reactiveresumeuser:${DBPASS}@127.0.0.1:5432/reactiveresumedb
AUTH_SECRET=$(pwgen -s 48 1)
ENCRYPTION_SECRET=$(pwgen -s 48 1)
STORAGE_BACKEND=local
LOCAL_STORAGE_PATH=$D/data
SMTP_HOST=127.0.0.1
SMTP_PORT=25
SMTP_FROM="Reactive Resume <reactiveresume@${PRIMARY}>"
SMTP_SECURE=false
AI_PROVIDER=openai-compatible
AI_MODEL=_chat_
AI_API_KEY=${AITOKEN}
AI_BASE_URL=http://127.0.0.1:8093/v1
# For the address above: only the provider of the server is used, the users cannot enter theirs
FLAG_ALLOW_UNSAFE_AI_BASE_URL=true
EOF2
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed reactiveresume.service 2> /dev/null
systemctl start reactiveresume.service
systemctl enable reactiveresume.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/api/health | grep -qE "200" && break
	[ $I -eq 60 ] && echo "reactiveresume: no answer on ${PORT}"
	sleep 1
done
# The first account, then the registration is closed
jq -n --arg n "${CLOUDNAME}" --arg e "${EMAIL}" --arg p "${PASSWD}" '{name:$n, username:$n, displayUsername:$n, email:$e, password:$p}' | \
	curl -s -o $D/signup.log -w '%{http_code}' -H "Content-Type: application/json" -H "Origin: https://reactiveresume.${PRIMARY}" -d @- http://127.0.0.1:${PORT}/api/auth/sign-up/email | grep -q 200 || echo "reactiveresume: admin account failed, see $D/signup.log"
echo "FLAG_DISABLE_SIGNUPS=true" >> $D/env
systemctl restart reactiveresume.service
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"reactiveresumedb\", \"dbuser\":\"reactiveresumeuser\", \"dbpass\":\"${DBPASS}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/reactiveresume.json
chown admin:admin /disk/admin/modules/_config_/reactiveresume.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
