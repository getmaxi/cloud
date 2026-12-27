#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset maxun##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
S3SECRET=$(pwgen -s 32 1)
AITOKEN="maxun.$(pwgen -s 32 1)"
D=/disk/admin/modules/maxun
M=/usr/local/modules/maxun
PORT=8407
SERVICES="maxunbrowser maxun"

systemctl stop $SERVICES
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS maxundb;
DROP USER IF EXISTS maxunuser;
CREATE USER maxunuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE maxundb OWNER maxunuser;
\q
EOF2
# Files in a bucket of the minio module, with a user limited to it
systemctl start minio.service
rm -rf $D
mkdir -p $D/mc $D/logs
read -r MINIOACCESS MINIOSECRET << EOF2
	$(jq -r ".accessKey,.secretKey" /disk/admin/modules/_config_/minio.json | xargs)
EOF2
cat > $D/mc/policy.json << EOF2
{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":["s3:*"],"Resource":["arn:aws:s3:::maxun-*"]}]}
EOF2
MC="mc --config-dir $D/mc --quiet"
for I in $(seq 30); do
	$MC alias set local http://127.0.0.1:9000 "$MINIOACCESS" "$MINIOSECRET" > /dev/null 2>&1 && break
	sleep 1
done
$MC admin user remove local maxun > /dev/null 2>&1
$MC admin user add local maxun "$S3SECRET" > /dev/null
$MC admin policy create local maxun $D/mc/policy.json > /dev/null
$MC admin policy attach local maxun --user maxun > /dev/null
rm -rf $D/mc
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"maxundb\", \"dbuser\":\"maxunuser\", \"dbpass\":\"${DBPASS}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/maxun.json
cat > $D/env << EOF2
HOME=$D
NODE_ENV=production
JWT_SECRET=$(pwgen -s 48 1)
SESSION_SECRET=$(pwgen -s 48 1)
ENCRYPTION_KEY=$(openssl rand -hex 32)
DB_HOST=127.0.0.1
DB_PORT=5432
DB_NAME=maxundb
DB_USER=maxunuser
DB_PASSWORD=${DBPASS}
MINIO_ENDPOINT=127.0.0.1
MINIO_PORT=9000
MINIO_ACCESS_KEY=maxun
MINIO_SECRET_KEY=${S3SECRET}
MINIO_PUBLIC_URL=https://maxun.${PRIMARY}/files
BACKEND_PORT=${PORT}
BACKEND_URL=https://maxun.${PRIMARY}
PUBLIC_URL=https://maxun.${PRIMARY}
VITE_BACKEND_URL=https://maxun.${PRIMARY}
VITE_PUBLIC_URL=https://maxun.${PRIMARY}
MAXUN_TELEMETRY=false
BROWSER_WS_HOST=127.0.0.1
BROWSER_LISTEN_HOST=127.0.0.1
BROWSER_WS_PORT=8408
BROWSER_HEALTH_PORT=8409
BROWSER_SERVICE_TOKEN=$(pwgen -s 32 1)
OPENAI_API_KEY=${AITOKEN}
OPENAI_BASE_URL=http://127.0.0.1:8093/v1
OPENAI_MODEL=_chat_
EOF2
# The address of the box is in the web app
cp -a $M/web $D/web
grep -rl "VITE_BACKEND_URL_PLACEHOLDER\|VITE_PUBLIC_URL_PLACEHOLDER" $D/web | xargs sed -i "s#http://VITE_[A-Z]*_URL_PLACEHOLDER#https://maxun.${PRIMARY}#g"
chown -R admin:admin $D
chmod 600 $D/env
systemctl reset-failed $SERVICES 2> /dev/null
systemctl start $SERVICES
systemctl enable $SERVICES
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/ | grep -q "200" && break
	[ $I -eq 120 ] && echo "maxun: no answer on ${PORT}"
	sleep 1
done
# The registration is refused by Apache: this is the only account. The tables are made just after the port opens
for I in $(seq 60); do
	jq -n --arg e "${EMAIL}" --arg p "${PASSWD}" '{email:$e, password:$p}' | \
		curl -s -o $D/register.log -w "%{http_code}" -H "Content-Type: application/json" -d @- http://127.0.0.1:${PORT}/auth/register | grep -q "200" && rm -f $D/register.log && break
	[ $I -eq 60 ] && echo "maxun: admin account failed: $(head -c 300 $D/register.log)"
	sleep 1
done
chown admin:admin /disk/admin/modules/_config_/maxun.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
