#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset lobechat##################"
systemctl stop lobechat.service
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
EMAIL="admin@${CLOUDNAME}.maxi.cloud"
PRIMARY="$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json).maxi.cloud"
KEY_VAULTS_SECRET=$(tr -dc 'a-f0-9' < /dev/urandom | head -c 32)
# 32 random bytes (32 hex characters were reported as low-entropy by better-auth)
BETTER_AUTH_SECRET=$(openssl rand -base64 32)
QSTASH_TOKEN=$(tr -dc 'a-f0-9' < /dev/urandom | head -c 32)
DBPASSP=$(pwgen -s -B -c -y -n -r "\"\!\'\`\$@~#%^&*()+={[}]|:;<>?/," 12 1)
AITOKEN="lobechat.$(pwgen -s 32 1)"
S3SECRET=$(pwgen -s 32 1)
BUCKET=lobechat

export PGPASSWORD=`jq -r .password /disk/admin/modules/_config_/postgresql.json`
su postgres -c "psql" << EOF
DROP DATABASE IF EXISTS lobechatdb;
CREATE DATABASE lobechatdb;
DROP USER IF EXISTS lobechatuser;
CREATE USER lobechatuser WITH ENCRYPTED PASSWORD '${DBPASSP}';
GRANT ALL PRIVILEGES ON DATABASE lobechatdb TO lobechatuser;
\c lobechatdb
GRANT ALL ON SCHEMA public TO lobechatuser;
CREATE EXTENSION vector;
\dx
\q
EOF
unset PGPASSWORD

rm -rf /disk/admin/modules/lobechat
mkdir /disk/admin/modules/lobechat

# Files (required to send a message) in one bucket of the minio module, user limited to it (as ragflow)
systemctl start minio.service
D=/disk/admin/modules/lobechat
mkdir -p $D/mc
read -r MINIOACCESS MINIOSECRET << EOF
	$(jq -r ".accessKey,.secretKey" /disk/admin/modules/_config_/minio.json | xargs)
EOF
cat > $D/mc/policy.json << EOF
{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":["s3:*"],"Resource":["arn:aws:s3:::${BUCKET}","arn:aws:s3:::${BUCKET}/*"]}]}
EOF
MC="mc --config-dir $D/mc --quiet"
for I in $(seq 30); do
	$MC alias set local http://127.0.0.1:9000 "$MINIOACCESS" "$MINIOSECRET" > /dev/null 2>&1 && break
	sleep 1
done
$MC rb --force local/$BUCKET > /dev/null 2>&1
$MC mb local/$BUCKET > /dev/null
$MC admin user remove local lobechat > /dev/null 2>&1
$MC admin user add local lobechat "$S3SECRET" > /dev/null
$MC admin policy create local lobechat $D/mc/policy.json > /dev/null
$MC admin policy attach local lobechat --user lobechat > /dev/null
rm -rf $D/mc

# DATABASE_DRIVER node: a local PostgreSQL (neon over TLS otherwise); pg_like: no pg_search extension (ParadeDB).
# The AI proxy of the cloud as the vLLM provider: plain chat completions (the OpenAI provider forces the Responses API),
# called by the server (env-configured proxy URLs may be local)
cat > /disk/admin/modules/lobechat/env << EOF
APP_URL=https://lobechat.${PRIMARY}
DATABASE_DRIVER=node
FTS_SEARCH_PROVIDER=pg_like
REDIS_URL=redis://localhost:6379
REDIS_PREFIX=lobechat

SMTP_HOST=${PRIMARY}
SMTP_PORT=465
SMTP_SECURE=false
SMTP_USER=${EMAIL}
SMTP_PASS=demodemo

DATABASE_URL=postgres://lobechatuser:${DBPASSP}@127.0.0.1:5432/lobechatdb?sslmode=disable

KEY_VAULTS_SECRET=${KEY_VAULTS_SECRET}
BETTER_AUTH_SECRET=${BETTER_AUTH_SECRET}
AUTH_SECRET=${BETTER_AUTH_SECRET}
QSTASH_TOKEN=${QSTASH_TOKEN}

# The server on the local S3 API, the browser (presigned URLs of uploads) on minios3
S3_ACCESS_KEY_ID=lobechat
S3_SECRET_ACCESS_KEY=${S3SECRET}
S3_ENDPOINT=https://minios3.${PRIMARY}
S3_INTERNAL_ENDPOINT=http://127.0.0.1:9000
S3_BUCKET=${BUCKET}
S3_REGION=us-east-1
S3_ENABLE_PATH_STYLE=1

ENABLED_OPENAI=0
VLLM_API_KEY=${AITOKEN}
VLLM_PROXY_URL=http://127.0.0.1:8091/ai/v1
VLLM_MODEL_LIST=-all,+_chat_,+_codechat_,+_mcp_
DEFAULT_AGENT_CONFIG="model=_chat_;provider=vllm"
EOF

chown -R admin:admin /disk/admin/modules/lobechat
# The migrations (db:migrate of package.json)
cd /usr/local/modules/lobechat
su -s /bin/sh admin -c "set -a; . /disk/admin/modules/lobechat/env; set +a; MIGRATION_DB=1 node_modules/.bin/tsx ./scripts/migrateServerDB/index.ts" > /disk/admin/modules/lobechat/migrate.log 2>&1 || echo "lobechat: migrations failed, see /disk/admin/modules/lobechat/migrate.log"

systemctl start lobechat.service
systemctl enable lobechat.service

# The admin account (the sign-up page) through better-auth
PASSWD=$(pwgen -s 16 1)
for I in $(seq 90); do
	curl -s -o /dev/null -f http://127.0.0.1:3210/signin && break
	sleep 2
done
curl -s -X POST http://127.0.0.1:3210/api/auth/sign-up/email -H "Content-Type: application/json" -H "Origin: https://lobechat.${PRIMARY}" \
	-d "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"name\":\"${CLOUDNAME}\"}" | grep -q '"user"' || echo "lobechat: admin sign-up failed"
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"lobechatdb\", \"dbuser\":\"lobechatuser\", \"dbpass\":\"${DBPASSP}\", \"s3user\":\"lobechat\", \"s3secret\":\"${S3SECRET}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/lobechat.json
chown admin:admin /disk/admin/modules/_config_/lobechat.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
