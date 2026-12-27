#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset caldiy##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/caldiy
M=/usr/local/modules/caldiy
PORT=8392

systemctl stop caldiy.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS caldiydb;
DROP USER IF EXISTS caldiyuser;
CREATE USER caldiyuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE caldiydb OWNER caldiyuser;
\q
EOF2
rm -rf $D
mkdir -p $D/apps/web/.next
URL=https://caldiy.${PRIMARY}
# The address is built in the server and the web app: a copy of both with the one of the box, the rest are links to the module
for F in $M/* $M/apps/* $M/apps/web/*; do
	T=$D/${F#$M/}
	[ -e "$T" ] || ln -s "$F" "$T"
done
(cd $M/apps/web/.next && find . -mindepth 1 -maxdepth 1 ! -name standalone ! -name 'trace*' ! -name diagnostics -exec cp -a {} $D/apps/web/.next/ \;)
rm $D/apps/web/public
cp -a $M/apps/web/public $D/apps/web/public
grep -rlI http://NEXT_PUBLIC_WEBAPP_URL_PLACEHOLDER $D/apps/web/.next $D/apps/web/public | xargs sed -i "s#http://NEXT_PUBLIC_WEBAPP_URL_PLACEHOLDER#${URL}#g"
cat > $D/env << EOF2
NODE_ENV=production
NEXT_TELEMETRY_DISABLED=1
CALCOM_TELEMETRY_DISABLED=1
NEXT_PUBLIC_LICENSE_CONSENT=agree
NEXT_PUBLIC_WEBAPP_URL=${URL}
NEXT_PUBLIC_WEBSITE_URL=${URL}
NEXT_PUBLIC_DISABLE_SIGNUP=true
NEXTAUTH_URL=${URL}/api/auth
NEXTAUTH_URL_INTERNAL=http://127.0.0.1:${PORT}/api/auth
AUTH_TRUST_HOST=true
NEXTAUTH_SECRET=$(pwgen -s 48 1)
CALENDSO_ENCRYPTION_KEY=$(pwgen -s 32 1)
CRON_API_KEY=$(pwgen -s 32 1)
ALLOWED_HOSTNAMES='"caldiy.${PRIMARY}"'
DATABASE_URL=postgresql://caldiyuser:${DBPASS}@127.0.0.1:5432/caldiydb
DATABASE_DIRECT_URL=postgresql://caldiyuser:${DBPASS}@127.0.0.1:5432/caldiydb
EMAIL_FROM=caldiy@${PRIMARY}
EMAIL_FROM_NAME=Cal.diy
EMAIL_SERVER_HOST=127.0.0.1
EMAIL_SERVER_PORT=25
# Used before the two above: no TLS, the certificate of the mail server is not the one of 127.0.0.1
EMAIL_SERVER="smtp://127.0.0.1:25?ignoreTLS=true"
EOF2
chmod 600 $D/env
chown -R admin:admin $D
(cd $M && set -a && . $D/env && node_modules/.bin/prisma migrate deploy --schema packages/prisma/schema.prisma && node_modules/.bin/ts-node --transpile-only scripts/seed-app-store.ts) > $D/migrate.log 2>&1 || echo "caldiy: migration failed, see $D/migrate.log"
systemctl reset-failed caldiy.service 2> /dev/null
systemctl start caldiy.service
systemctl enable caldiy.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/auth/login | grep -qE "200|30." && break
	[ $I -eq 120 ] && echo "caldiy: no answer on ${PORT}"
	sleep 1
done
# The form of its setup page, refused once there is an account
jq -n --arg n "${CLOUDNAME}" --arg e "${EMAIL}" --arg p "${PASSWD}" '{username:$n, full_name:($n + " Admin"), email_address:$e, password:$p}' | \
	curl -s -o /dev/null -w "%{http_code}" -H "Content-Type: application/json" -d @- http://127.0.0.1:${PORT}/api/auth/setup | grep -q 200 || echo "caldiy: admin account failed"
su postgres -c "psql -q -d caldiydb" << EOF2
UPDATE users SET "completedOnboarding" = true;
EOF2
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"caldiydb\", \"dbuser\":\"caldiyuser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/caldiy.json
chown admin:admin /disk/admin/modules/_config_/caldiy.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
