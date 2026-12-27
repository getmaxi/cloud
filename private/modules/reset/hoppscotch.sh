#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset hoppscotch##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
ID=$(pwgen -s -A 24 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/hoppscotch
M=/usr/local/modules/hoppscotch
PORT=8412
URL=https://hoppscotch.${PRIMARY}

systemctl stop hoppscotch.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS hoppscotchdb;
DROP USER IF EXISTS hoppscotchuser;
CREATE USER hoppscotchuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE hoppscotchdb OWNER hoppscotchuser;
\q
EOF2
rm -rf $D
mkdir -p $D/web/admin
cat > $D/env << EOF2
HOME=$D
NODE_ENV=production
PRODUCTION=true
PORT=$PORT
DATABASE_URL=postgresql://hoppscotchuser:${DBPASS}@127.0.0.1:5432/hoppscotchdb
DATA_ENCRYPTION_KEY=$(pwgen -s 32 1)
WHITELISTED_ORIGINS=$URL
TRUST_PROXY=true
ENABLE_SUBPATH_BASED_ACCESS=true
VITE_BASE_URL=$URL
VITE_SHORTCODE_BASE_URL=$URL
VITE_ADMIN_URL=$URL/admin
VITE_BACKEND_GQL_URL=$URL/backend/graphql
VITE_BACKEND_WS_URL=wss://hoppscotch.${PRIMARY}/backend/graphql
VITE_BACKEND_API_URL=$URL/backend/v1
EOF2
chmod 600 $D/env
# Configuration of the web app and of the dashboard, as import-meta-env of the docker image
JSON=$(jq -nc --arg u "$URL" --arg w "wss://hoppscotch.${PRIMARY}" '{VITE_BASE_URL:$u, VITE_SHORTCODE_BASE_URL:$u, VITE_ADMIN_URL:($u + "/admin"), VITE_BACKEND_GQL_URL:($u + "/backend/graphql"), VITE_BACKEND_WS_URL:($w + "/backend/graphql"), VITE_BACKEND_API_URL:($u + "/backend/v1"), VITE_APP_TOS_LINK:"", VITE_APP_PRIVACY_POLICY_LINK:"", VITE_PROXYSCOTCH_ACCESS_TOKEN:"", ENABLE_SUBPATH_BASED_ACCESS:"true"}')
for I in web web/admin; do
	sed "s#\"import_meta_env_placeholder\"#${JSON}#" $M/$I/index.orig.html > $D/$I/index.html
done
chown -R admin:admin $D
su admin -c "cd $M/backend && set -a && . $D/env && node_modules/.bin/prisma migrate deploy" > $D/install.log 2>&1 || echo "hoppscotch: migration failed, see $D/install.log"
systemctl reset-failed hoppscotch.service 2> /dev/null
systemctl start hoppscotch.service
systemctl enable hoppscotch.service
waitPing() {
	for I in $(seq 90); do
		curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/ping | grep -q "200" && return
		sleep 1
	done
	echo "hoppscotch: no answer on ${PORT}"
}
waitPing
# The wizard: sign-in by a link sent by mail (it has no password), then it stops by itself to read its configuration again
jq -n --arg f "hoppscotch@${PRIMARY}" '{VITE_ALLOWED_AUTH_PROVIDERS:"EMAIL", MAILER_SMTP_ENABLE:"true", MAILER_USE_CUSTOM_CONFIGS:"true", MAILER_SMTP_HOST:"127.0.0.1", MAILER_SMTP_PORT:"25", MAILER_SMTP_SECURE:"false", MAILER_SMTP_IGNORE_TLS:"true", MAILER_TLS_REJECT_UNAUTHORIZED:"false", MAILER_ADDRESS_FROM:$f}' | \
	curl -s -o $D/setup.log -w '%{http_code}' -H "Content-Type: application/json" -d @- http://127.0.0.1:${PORT}/v1/onboarding/config | grep -q 201 || echo "hoppscotch: wizard failed, see $D/setup.log"
sleep 7
systemctl restart hoppscotch.service
waitPing
# The first account would be the administrator: made here, nobody else can take it
su postgres -c "psql -q -d hoppscotchdb" << EOF2
INSERT INTO "User" (uid, "displayName", email, "isAdmin") VALUES ('${ID}', '${CLOUDNAME}', '${EMAIL}', true);
INSERT INTO "Account" (id, "userId", provider, "providerAccountId") VALUES ('a${ID}', '${ID}', 'magic', '${EMAIL}');
EOF2
echo "{\"email\":\"${EMAIL}\", \"dbname\":\"hoppscotchdb\", \"dbuser\":\"hoppscotchuser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/hoppscotch.json
chown admin:admin /disk/admin/modules/_config_/hoppscotch.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
