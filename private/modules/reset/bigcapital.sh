#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset bigcapital##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
S3SECRET=$(pwgen -s 32 1)
AITOKEN="bigcapital.$(pwgen -s 32 1)"
D=/disk/admin/modules/bigcapital
M=/usr/local/modules/bigcapital
PORT=8388

systemctl stop bigcapital.service
# Each organization has its own database
MYSQL="mysql --defaults-file=/disk/admin/modules/mysql/conf.txt"
$MYSQL -N -e "SHOW DATABASES LIKE 'bigcapital\_%'" | while read -r DB; do
	echo "DROP DATABASE \`$DB\`;" | $MYSQL
done
$MYSQL << EOF2
CREATE DATABASE bigcapital_system CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
DROP USER IF EXISTS 'bigcapitalUser'@'localhost';
-- Its old driver doesn't know the default authentication of MySQL 8
CREATE USER 'bigcapitalUser'@'localhost' IDENTIFIED WITH mysql_native_password BY '${DBPASS}';
GRANT ALL PRIVILEGES ON \`bigcapital\_%\`.* TO 'bigcapitalUser'@'localhost';
FLUSH PRIVILEGES;
EOF2

# Files in a bucket of the minio module, with a user limited to it
systemctl start minio.service
rm -rf $D
mkdir -p $D/mc
read -r MINIOACCESS MINIOSECRET << EOF2
	$(jq -r ".accessKey,.secretKey" /disk/admin/modules/_config_/minio.json | xargs)
EOF2
cat > $D/mc/policy.json << EOF2
{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":["s3:*"],"Resource":["arn:aws:s3:::bigcapital","arn:aws:s3:::bigcapital/*"]}]}
EOF2
MC="mc --config-dir $D/mc --quiet"
for I in $(seq 30); do
	$MC alias set local http://127.0.0.1:9000 "$MINIOACCESS" "$MINIOSECRET" > /dev/null 2>&1 && break
	sleep 1
done
$MC rb --force local/bigcapital > /dev/null 2>&1
$MC mb local/bigcapital > /dev/null
$MC admin user remove local bigcapital > /dev/null 2>&1
$MC admin user add local bigcapital "$S3SECRET" > /dev/null
$MC admin policy create local bigcapital $D/mc/policy.json > /dev/null
$MC admin policy attach local bigcapital --user bigcapital > /dev/null
rm -rf $D/mc

cat > $D/env << EOF2
NODE_ENV=production
PORT=${PORT}
APP_JWT_SECRET=$(pwgen -s 48 1)
TWO_FACTOR_ENCRYPTION_KEY=$(openssl rand -hex 32)
BASE_URL=https://bigcapital.${PRIMARY}
DB_HOST=127.0.0.1
DB_USER=bigcapitalUser
DB_PASSWORD=${DBPASS}
DB_CHARSET=utf8
SYSTEM_DB_NAME=bigcapital_system
TENANT_DB_NAME_PERFIX=bigcapital_tenant_
REDIS_HOST=127.0.0.1
REDIS_DB=35
QUEUE_HOST=127.0.0.1
MAIL_HOST=127.0.0.1
MAIL_PORT=25
MAIL_SECURE=false
MAIL_FROM_NAME=Bigcapital
MAIL_FROM_ADDRESS=bigcapital@${PRIMARY}
SIGNUP_ALLOWED_EMAILS=${EMAIL}
GOTENBERG_URL=http://127.0.0.1:8255
GOTENBERG_DOCS_URL=http://127.0.0.1:${PORT}/public/
S3_REGION=us-east-1
S3_ACCESS_KEY_ID=bigcapital
S3_SECRET_ACCESS_KEY=${S3SECRET}
S3_ENDPOINT=http://127.0.0.1:9000
S3_BUCKET=bigcapital
S3_FORCE_PATH_STYLE=true
AI_ASSISTANT_ENABLED=true
OPENAI_BASE_URL=http://127.0.0.1:8093/v1
OPENAI_API_KEY=${AITOKEN}
OPENAI_MODEL=_chat_
EOF2
chmod 600 $D/env
chown -R admin:admin $D
(cd $M/packages/server && set -a && . $D/env && node dist/cli.js system:migrate:latest > $D/migrate.log 2>&1) || echo "bigcapital: migration failed, see $D/migrate.log"
systemctl reset-failed bigcapital.service 2> /dev/null
systemctl start bigcapital.service
systemctl enable bigcapital.service
for I in $(seq 90); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/api/auth/meta | grep -qE "200" && break
	[ $I -eq 90 ] && echo "bigcapital: no answer on ${PORT}"
	sleep 1
done
# The administrator (SIGNUP_ALLOWED_EMAILS: nobody else can sign up), then the organization of the setup wizard
API=http://127.0.0.1:${PORT}/api
post() {
	curl -s -H "Content-Type: application/json" -H "Authorization: Bearer $TOKEN" -H "organization-id: $ORG" -d @- $API/$1
}
jq -n --arg n "${CLOUDNAME}" --arg e "${EMAIL}" --arg p "${PASSWD}" '{firstName:$n, lastName:"Admin", email:$e, password:$p}' | post auth/signup > /dev/null
LOGIN=$(jq -n --arg e "${EMAIL}" --arg p "${PASSWD}" '{email:$e, password:$p}' | post auth/signin)
TOKEN=$(echo "$LOGIN" | jq -r '.access_token // empty')
ORG=$(echo "$LOGIN" | jq -r '.organization_id // empty')
[ -n "$TOKEN" ] || echo "bigcapital: admin account failed"
jq -n --arg n "${CLOUDNAME}" '{name:$n, location:"US", baseCurrency:"USD", timezone:"America/Los_Angeles", fiscalYear:"january", language:"en", dateFormat:"MM/DD/yyyy"}' | post organization/build > /dev/null
for I in $(seq 120); do
	[ "$($MYSQL -N -e "SELECT COUNT(*) FROM bigcapital_system.TENANTS WHERE INITIALIZED_AT IS NOT NULL AND SEEDED_AT IS NOT NULL")" = 1 ] && break
	[ $I -eq 120 ] && echo "bigcapital: organization failed"
	sleep 1
done
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"bigcapital_system\", \"dbuser\":\"bigcapitalUser\", \"dbpass\":\"${DBPASS}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/bigcapital.json
chown admin:admin /disk/admin/modules/_config_/bigcapital.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
