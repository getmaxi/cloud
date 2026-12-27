#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset activepieces##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
AITOKEN="activepieces.$(pwgen -s 32 1)"
D=/disk/admin/modules/activepieces
M=/usr/local/modules/activepieces
PORT=8369

systemctl stop activepiecesworker.service activepieces.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS activepiecesdb;
DROP USER IF EXISTS activepiecesuser;
CREATE USER activepiecesuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE activepiecesdb OWNER activepiecesuser;
\q
EOF2
su postgres -c "psql -q -d activepiecesdb" << EOF2
CREATE EXTENSION IF NOT EXISTS "vector";
EOF2
redis-cli -n 31 flushdb > /dev/null
rm -rf $D
mkdir -p $D/cache
JWT=$(openssl rand -hex 32)
cat > $D/env << EOF2
NODE_ENV=production
HOME=$D
AP_PORT=${PORT}
AP_CONTAINER_TYPE=APP
AP_ENVIRONMENT=prod
AP_EDITION=ce
AP_FRONTEND_URL=https://activepieces.${PRIMARY}
AP_INTERNAL_URL=http://127.0.0.1:${PORT}
AP_ENGINE_EXECUTABLE_PATH=dist/packages/engine/main.js
AP_ENCRYPTION_KEY=$(openssl rand -hex 16)
AP_JWT_SECRET=${JWT}
AP_WORKER_TOKEN=$(cd $M && node -e 'process.stdout.write(require("jsonwebtoken").sign({id:crypto.randomUUID(), type:"WORKER"}, process.argv[1], {expiresIn:"100y", keyid:"1", algorithm:"HS256", issuer:"activepieces"}))' ${JWT})
AP_DB_TYPE=POSTGRES
AP_POSTGRES_HOST=127.0.0.1
AP_POSTGRES_PORT=5432
AP_POSTGRES_DATABASE=activepiecesdb
AP_POSTGRES_USERNAME=activepiecesuser
AP_POSTGRES_PASSWORD=${DBPASS}
AP_REDIS_HOST=127.0.0.1
AP_REDIS_PORT=6379
AP_REDIS_DB=31
AP_EXECUTION_MODE=UNSANDBOXED
AP_FLOW_TIMEOUT_SECONDS=600
AP_WEBHOOK_TIMEOUT_SECONDS=30
AP_TRIGGER_DEFAULT_POLL_INTERVAL=5
AP_WORKER_CONCURRENCY=2
AP_TELEMETRY_ENABLED=false
AP_SMTP_HOST=127.0.0.1
AP_SMTP_PORT=25
AP_SMTP_SENDER_EMAIL=activepieces@${PRIMARY}
AP_SMTP_SENDER_NAME=Activepieces
EOF2
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed activepieces.service 2> /dev/null
systemctl start activepieces.service
systemctl enable activepieces.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/api/v1/flags | grep -qE "200" && break
	[ $I -eq 120 ] && echo "activepieces: no answer on ${PORT}"
	sleep 1
done
# Only the first account can register
jq -n --arg n "${CLOUDNAME}" --arg e "${EMAIL}" --arg p "${PASSWD}" '{email:$e, password:$p, firstName:$n, lastName:"Admin", trackEvents:false, newsLetter:false}' | \
	curl -s -o $D/signup.log -w '%{http_code}' -H "Content-Type: application/json" -d @- http://127.0.0.1:${PORT}/api/v1/authentication/sign-up | grep -q 20 || echo "activepieces: admin account failed, see $D/signup.log"
# AI provider of the platform, for its AI pieces
TOKEN=$(jq -r ".token // empty" $D/signup.log)
jq -n --arg t "${AITOKEN}" '{displayName:"mAxI", provider:"custom", config:{apiKeyHeader:"Authorization", baseUrl:"http://127.0.0.1:8093/v1", apiStyle:"chat", models:[{modelId:"_chat_", modelName:"mAxI", modelType:"text"}]}, auth:{apiKey:("Bearer " + $t)}}' | \
	curl -s -o $D/ai.log -w "%{http_code}" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d @- http://127.0.0.1:${PORT}/api/v1/ai-providers | grep -q 20 || echo "activepieces: AI provider failed, see $D/ai.log"
systemctl start activepiecesworker.service
systemctl enable activepiecesworker.service
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"activepiecesdb\", \"dbuser\":\"activepiecesuser\", \"dbpass\":\"${DBPASS}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/activepieces.json
chown admin:admin /disk/admin/modules/_config_/activepieces.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
