#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset atlascmms##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
S3SECRET=$(pwgen -s 32 1)
D=/disk/admin/modules/atlascmms
M=/usr/local/modules/atlascmms
PORT=8380

systemctl stop atlascmms.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS atlascmmsdb;
DROP USER IF EXISTS atlascmmsuser;
CREATE USER atlascmmsuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE atlascmmsdb OWNER atlascmmsuser;
\q
EOF2

# Files in a bucket of the minio module, with a user limited to it
systemctl start minio.service
rm -rf $D
mkdir -p $D/mc
read -r MINIOACCESS MINIOSECRET << EOF2
	$(jq -r ".accessKey,.secretKey" /disk/admin/modules/_config_/minio.json | xargs)
EOF2
cat > $D/mc/policy.json << EOF2
{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":["s3:*"],"Resource":["arn:aws:s3:::atlascmms","arn:aws:s3:::atlascmms/*"]}]}
EOF2
MC="mc --config-dir $D/mc --quiet"
for I in $(seq 30); do
	$MC alias set local http://127.0.0.1:9000 "$MINIOACCESS" "$MINIOSECRET" > /dev/null 2>&1 && break
	sleep 1
done
$MC rb --force local/atlascmms > /dev/null 2>&1
$MC mb local/atlascmms > /dev/null
$MC admin user remove local atlascmms > /dev/null 2>&1
$MC admin user add local atlascmms "$S3SECRET" > /dev/null
$MC admin policy create local atlascmms $D/mc/policy.json > /dev/null
$MC admin policy attach local atlascmms --user atlascmms > /dev/null
rm -rf $D/mc

# The links to the files are signed for localhost:9000 (ProxyPreserveHost off of its /storage)
# ALLOWED_ORGANIZATION_ADMINS: nobody else can sign up without an invitation
cat > $D/env << EOF2
SERVER_ADDRESS=127.0.0.1
SERVER_PORT=${PORT}
DB_URL=127.0.0.1:5432/atlascmmsdb
DB_USER=atlascmmsuser
DB_PWD=${DBPASS}
JWT_SECRET_KEY=$(openssl rand -base64 32)
PUBLIC_API_URL=https://atlascmms.${PRIMARY}/api
PUBLIC_FRONT_URL=https://atlascmms.${PRIMARY}
ALLOWED_ORGANIZATION_ADMINS=${EMAIL}
ENABLE_EMAIL_NOTIFICATIONS=true
INVITATION_VIA_EMAIL=false
MAIL_TYPE=smtp
MAIL_RECIPIENTS=${EMAIL}
SMTP_HOST=127.0.0.1
SMTP_PORT=25
SMTP_FROM=atlascmms@${PRIMARY}
SPRING_MAIL_PROPERTIES_MAIL_SMTP_AUTH=false
SPRING_MAIL_PROPERTIES_MAIL_SMTP_STARTTLS_ENABLE=false
STORAGE_TYPE=minio
MINIO_ENDPOINT=http://localhost:9000
MINIO_BUCKET=atlascmms
MINIO_ACCESS_KEY=atlascmms
MINIO_SECRET_KEY=${S3SECRET}
PUBLIC_MINIO_ENDPOINT=https://atlascmms.${PRIMARY}/storage
EOF2
# The web app reads its settings there
cp -a $M/web $D/web
cat > $D/web/runtime-env.js << EOF2
window.__RUNTIME_CONFIG__ = {"API_URL":"/api", "NODE_ENV":"production", "HOME_URL":"https://atlascmms.${PRIMARY}", "INVITATION_VIA_EMAIL":"false", "CLOUD_VERSION":"false", "ENABLE_SSO":"false", "LDAP_ENABLED":"false"};
EOF2
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed atlascmms.service 2> /dev/null
systemctl start atlascmms.service
systemctl enable atlascmms.service
# The first start creates about 500 tables and changes
for I in $(seq 300); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/auth/me | grep -qE "200|401|403" && break
	[ $I -eq 300 ] && echo "atlascmms: no answer on ${PORT}"
	sleep 1
done
jq -n --arg n "${CLOUDNAME}" --arg e "${EMAIL}" --arg p "${PASSWD}" '{email:$e, password:$p, firstName:$n, lastName:"Admin", phone:"", companyName:$n, employeesCount:1, language:"EN", skipMailSending:true}' | \
	curl -s -H "Content-Type: application/json" -d @- http://127.0.0.1:${PORT}/auth/signup | jq -e ".success" > /dev/null || echo "atlascmms: admin account failed"
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"atlascmmsdb\", \"dbuser\":\"atlascmmsuser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/atlascmms.json
chown admin:admin /disk/admin/modules/_config_/atlascmms.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
