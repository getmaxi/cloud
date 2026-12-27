#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset openreader##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/openreader
M=/usr/local/modules/openreader
PORT=8417
S3SECRET=$(pwgen -s 32 1)
URL=https://openreader.${PRIMARY}

systemctl stop openreader.service
# Files in a bucket of the minio module, with a user limited to it
systemctl start minio.service
rm -rf $D
mkdir -p $D/mc
read -r MINIOACCESS MINIOSECRET << EOF2
	$(jq -r ".accessKey,.secretKey" /disk/admin/modules/_config_/minio.json | xargs)
EOF2
cat > $D/mc/policy.json << EOF2
{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":["s3:*"],"Resource":["arn:aws:s3:::openreader","arn:aws:s3:::openreader/*"]}]}
EOF2
MC="mc --config-dir $D/mc --quiet"
for I in $(seq 30); do
	$MC alias set local http://127.0.0.1:9000 "$MINIOACCESS" "$MINIOSECRET" > /dev/null 2>&1 && break
	sleep 1
done
$MC rb --force local/openreader > /dev/null 2>&1
$MC mb local/openreader > /dev/null
$MC admin user remove local openreader > /dev/null 2>&1
$MC admin user add local openreader "$S3SECRET" > /dev/null
$MC admin policy create local openreader $D/mc/policy.json > /dev/null
$MC admin policy attach local openreader --user openreader > /dev/null
rm -rf $D/mc
mkdir -p $D/docstore/library $D/cache/route-cache
# The password of the first start is only good to choose another one: FIRST
FIRST=$(pwgen -s 24 1)
cat > $D/env << EOF2
HOME=$D
PATH=$M/bin:/usr/local/bin:/usr/bin:/bin
NODE_ENV=production
NEXT_TELEMETRY_DISABLED=1
HOSTNAME=127.0.0.1
PORT=$PORT
BASE_URL=$URL
AUTH_SECRET=$(pwgen -s 44 1)
SQLITE_DB_PATH=$D/docstore/sqlite3.db
IMPORT_LIBRARY_DIRS=$D/docstore/library
USE_EMBEDDED_WEED_MINI=false
S3_BUCKET=openreader
S3_REGION=us-east-1
S3_INTERNAL_ENDPOINT=http://127.0.0.1:9000
S3_BROWSER_TRANSPORT=proxy
S3_FORCE_PATH_STYLE=true
S3_ACCESS_KEY_ID=openreader
S3_SECRET_ACCESS_KEY=$S3SECRET
EMBEDDED_NATS_PORT=8414
EMBEDDED_NATS_MONITOR_PORT=8415
EMBEDDED_NATS_STORE_DIR=$D/docstore/nats
EMBEDDED_COMPUTE_WORKER_PORT=8416
COMPUTE_WORKER_HOST=127.0.0.1
COMPUTE_WORKER_PUBLIC_URL=$URL
FFMPEG_BIN=/usr/bin/ffmpeg
BOOTSTRAP_ADMIN_EMAIL=$EMAIL
BOOTSTRAP_ADMIN_PASSWORD=$FIRST
RUNTIME_SEED_JSON={"version":1,"runtimeConfig":{"signupPolicy":"closed","allowAnonymousSessions":false}}
EOF2
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed openreader.service 2> /dev/null
systemctl start openreader.service
systemctl enable openreader.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/signin | grep -q "200" && break
	[ $I -eq 120 ] && echo "openreader: no answer on ${PORT}"
	sleep 1
done
# The cookies by hand: curl keeps no Secure cookie of a http answer with another Host
api() {
	curl -s -D $D/headers -H "Cookie: $COOKIE" -o $D/setup.log -w '%{http_code}' -H "Content-Type: application/json" -H "Origin: $URL" -H "Host: openreader.${PRIMARY}" -H "X-Forwarded-Proto: https" -d @- http://127.0.0.1:${PORT}/api/auth/$1
}
COOKIE=""
jq -n --arg e "${EMAIL}" --arg p "${FIRST}" '{email:$e, password:$p}' | api sign-in/email | grep -q 200 || echo "openreader: login failed, see $D/setup.log"
COOKIE=$(sed -n "s/^[Ss]et-[Cc]ookie: \([^;]*\).*/\1/p" $D/headers | paste -sd ";")
jq -n --arg n "${CLOUDNAME}" '{name:$n}' | api update-user > /dev/null
jq -n --arg o "${FIRST}" --arg p "${PASSWD}" '{currentPassword:$o, newPassword:$p, revokeOtherSessions:true}' | api change-password | grep -q 200 || echo "openreader: password failed, see $D/setup.log"
rm -f $D/headers
sed -i "/^BOOTSTRAP_ADMIN/d" $D/env
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/openreader.json
chown admin:admin /disk/admin/modules/_config_/openreader.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
