#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset kaneo##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/kaneo
M=/usr/local/modules/kaneo
PORT=8336

systemctl stop kaneo.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS kaneodb;
DROP USER IF EXISTS kaneouser;
CREATE USER kaneouser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE kaneodb OWNER kaneouser;
\q
EOF2
rm -rf $D
mkdir -p $D
cat > $D/env << EOF2
NODE_ENV=production
HOST=127.0.0.1
PORT=${PORT}
KANEO_CLIENT_URL=https://kaneo.${PRIMARY}
KANEO_API_URL=https://kaneo.${PRIMARY}/api
KANEO_INTERNAL_API_URL=http://127.0.0.1:${PORT}
DATABASE_URL=postgresql://kaneouser:${DBPASS}@127.0.0.1:5432/kaneodb
AUTH_SECRET=$(pwgen -s 48 1)
SMTP_HOST=127.0.0.1
SMTP_PORT=25
SMTP_SECURE=false
SMTP_REQUIRE_TLS=false
SMTP_FROM=kaneo@${PRIMARY}
DISABLE_EMAIL_OTP_SIGN_IN=true
EOF2
# The web app has placeholders for the address of the box
cp -a $M/web.dist $D/web
find $D/web -name '*.js' | while read -r F; do
	KANEO_API_URL="https://kaneo.${PRIMARY}/api" KANEO_CLIENT_URL="https://kaneo.${PRIMARY}" LC_ALL=C awk -v mode=bundle -f $M/apps/web/env.awk "$F" > $D/bundle.js && cat $D/bundle.js > "$F"
done
rm -f $D/bundle.js
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed kaneo.service 2> /dev/null
systemctl start kaneo.service
systemctl enable kaneo.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/api/health | grep -qE "200" && break
	[ $I -eq 60 ] && echo "kaneo: no answer on ${PORT}"
	sleep 1
done
# The first account, then the registration is closed
jq -n --arg n "${CLOUDNAME}" --arg e "${EMAIL}" --arg p "${PASSWD}" '{name:$n, email:$e, password:$p}' | \
	curl -sf -o /dev/null -D $D/headers -H "Content-Type: application/json" -H "Origin: https://kaneo.${PRIMARY}" -d @- http://127.0.0.1:${PORT}/api/auth/sign-up/email || echo "kaneo: admin account failed"
# Its first screen: a workspace. The cookies are for the https address: sent by hand
COOKIE=$(sed -n 's/^[Ss]et-[Cc]ookie: \([^;]*\);.*/\1/p' $D/headers | paste -sd ";")
jq -n --arg n "${CLOUDNAME}" '{name:$n, slug:$n}' | \
	curl -sf -o /dev/null -H "Cookie: $COOKIE" -H "Content-Type: application/json" -H "Origin: https://kaneo.${PRIMARY}" -d @- http://127.0.0.1:${PORT}/api/auth/organization/create || echo "kaneo: workspace failed"
rm -f $D/headers
echo "DISABLE_REGISTRATION=true" >> $D/env
# Its page is a static file of Apache: it wants the API up
systemctl stop kaneo.service
systemctl reset-failed kaneo.service 2> /dev/null
systemctl start kaneo.service
systemctl enable kaneo.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/api/health | grep -qE "200" && break
	[ $I -eq 60 ] && echo "kaneo: no answer on ${PORT}"
	sleep 1
done
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"kaneodb\", \"dbuser\":\"kaneouser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/kaneo.json
chown admin:admin /disk/admin/modules/_config_/kaneo.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
