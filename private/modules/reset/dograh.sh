#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset dograh##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
S3SECRET=$(pwgen -s 32 1)
AITOKEN="dograh.$(pwgen -s 32 1)"
D=/disk/admin/modules/dograh
M=/usr/local/modules/dograh
PORT=8393
PORTWEB=8394
SERVICES="dograh dograhworker dograhcampaign dograhweb"

systemctl stop $SERVICES
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS dograhdb;
DROP USER IF EXISTS dograhuser;
CREATE USER dograhuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE dograhdb OWNER dograhuser;
\c dograhdb
CREATE EXTENSION IF NOT EXISTS vector;
\q
EOF2
redis-cli -n 37 flushdb > /dev/null

# Files in a bucket of the minio module, with a user limited to it
systemctl start minio.service
rm -rf $D
mkdir -p $D/mc $D/cache
read -r MINIOACCESS MINIOSECRET << EOF2
	$(jq -r ".accessKey,.secretKey" /disk/admin/modules/_config_/minio.json | xargs)
EOF2
cat > $D/mc/policy.json << EOF2
{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":["s3:*"],"Resource":["arn:aws:s3:::dograh","arn:aws:s3:::dograh/*"]}]}
EOF2
MC="mc --config-dir $D/mc --quiet"
for I in $(seq 30); do
	$MC alias set local http://127.0.0.1:9000 "$MINIOACCESS" "$MINIOSECRET" > /dev/null 2>&1 && break
	sleep 1
done
$MC rb --force local/dograh > /dev/null 2>&1
$MC mb local/dograh > /dev/null
$MC admin user remove local dograh > /dev/null 2>&1
$MC admin user add local dograh "$S3SECRET" > /dev/null
$MC admin policy create local dograh $D/mc/policy.json > /dev/null
$MC admin policy attach local dograh --user dograh > /dev/null
rm -rf $D/mc

cat > $D/env << EOF2
HOME=$D
ENVIRONMENT=production
DEPLOYMENT_MODE=oss
AUTH_PROVIDER=local
LOG_LEVEL=INFO
PUBLIC_BASE_URL=https://dograh.${PRIMARY}
BACKEND_API_ENDPOINT=https://dograh.${PRIMARY}
UI_APP_URL=https://dograh.${PRIMARY}
BACKEND_URL=http://127.0.0.1:${PORT}
DATABASE_URL=postgresql+asyncpg://dograhuser:${DBPASS}@127.0.0.1:5432/dograhdb
REDIS_URL=redis://127.0.0.1:6379/37
ENABLE_AWS_S3=false
MINIO_ENDPOINT=localhost:9000
MINIO_PUBLIC_ENDPOINT=https://dograh.${PRIMARY}
MINIO_ACCESS_KEY=dograh
MINIO_SECRET_KEY=${S3SECRET}
MINIO_BUCKET=dograh
MINIO_SECURE=false
OSS_JWT_SECRET=$(pwgen -s 48 1)
TELEPHONY_WS_TOKEN_SECRET=$(pwgen -s 48 1)
DOGRAH_DEVOPS_SECRET=$(pwgen -s 32 1)
ENABLE_TELEMETRY=false
NEXT_TELEMETRY_DISABLED=1
EOF2
chmod 600 $D/env
chown -R admin:admin $D
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"dograhdb\", \"dbuser\":\"dograhuser\", \"dbpass\":\"${DBPASS}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/dograh.json
chown admin:admin /disk/admin/modules/_config_/dograh.json
(cd $M && set -a && . $D/env && venv/bin/python -m alembic -c api/alembic.ini upgrade head > $D/migrate.log 2>&1) || echo "dograh: migration failed, see $D/migrate.log"
startDograh() {
	systemctl reset-failed $SERVICES 2> /dev/null
	systemctl restart $SERVICES
	systemctl enable $SERVICES
	for I in $(seq 120); do
		curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/api/v1/health | grep -qE "200" && \
			curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORTWEB}/auth/login | grep -qE "200" && break
		[ $I -eq 120 ] && echo "dograh: no answer on ${PORT} or ${PORTWEB}"
		sleep 1
	done
}
startDograh
# The first account, then the registration is closed
TOKEN=$(jq -n --arg n "${CLOUDNAME}" --arg e "${EMAIL}" --arg p "${PASSWD}" '{name:$n, email:$e, password:$p}' | \
	curl -s -H "Content-Type: application/json" -d @- http://127.0.0.1:${PORT}/api/v1/auth/signup | jq -r ".token // empty")
[ -z "$TOKEN" ] && echo "dograh: admin account failed"
# AI provider. A model configuration also needs a speech-to-text and a text-to-speech service: the user adds them
jq -n --arg t "${AITOKEN}" '{name:"mAxI.Cloud", provider:"openai", credentials:{api_key:$t}, connection_settings:{base_url:"http://127.0.0.1:8093/v1"}}' | \
	curl -s -o $D/ai.log -w "%{http_code}" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d @- http://127.0.0.1:${PORT}/api/v1/model-connections/provider-connections | grep -q 20 || echo "dograh: AI provider failed, see $D/ai.log"
echo "ENABLE_SIGNUP=false" >> $D/env
startDograh

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
