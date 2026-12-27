#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset rybbit##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
DBPASSC=$(pwgen -s 16 1)
CHPASS=$(jq -r ".password" /disk/admin/modules/_config_/clickhouse.json)
D=/disk/admin/modules/rybbit
M=/usr/local/modules/rybbit
PORT=8381
PORTWEB=8382

systemctl stop rybbitweb.service rybbit.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS rybbitdb;
DROP USER IF EXISTS rybbituser;
CREATE USER rybbituser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE rybbitdb OWNER rybbituser;
\q
EOF2
systemctl start clickhouse.service
for I in $(seq 60); do
	clickhouse-client --port 8195 --password "$CHPASS" -q "SELECT 1" > /dev/null 2>&1 && break
	sleep 1
done
clickhouse-client --port 8195 --password "$CHPASS" -n << EOF2
DROP DATABASE IF EXISTS rybbitdb;
CREATE DATABASE rybbitdb;
DROP USER IF EXISTS rybbit_query;
EOF2
rm -rf $D
mkdir -p $D
# It connects to clickhouse as default: it creates there the user rybbit_query, limited to the events, for the custom queries.
# CLUSTER_WORKERS=0: one process
cat > $D/env << EOF2
NODE_ENV=production
CLICKHOUSE_HOST=http://127.0.0.1:8194
CLICKHOUSE_DB=rybbitdb
CLICKHOUSE_PASSWORD=${CHPASS}
CLICKHOUSE_QUERY_PASSWORD=${DBPASSC}
POSTGRES_HOST=127.0.0.1
POSTGRES_PORT=5432
POSTGRES_DB=rybbitdb
POSTGRES_USER=rybbituser
POSTGRES_PASSWORD=${DBPASS}
REDIS_HOST=127.0.0.1
REDIS_PORT=6379
BETTER_AUTH_SECRET=$(pwgen -s 48 1)
BASE_URL=https://rybbit.${PRIMARY}
DISABLE_TELEMETRY=true
CLUSTER_WORKERS=0
EOF2
chmod 600 $D/env
chown -R admin:admin $D
(cd $M/server && set -a && . $D/env && ./node_modules/.bin/drizzle-kit migrate --config=drizzle.config.ts > $D/migrate.log 2>&1) || echo "rybbit: migration failed, see $D/migrate.log"
startRybbit() {
	systemctl reset-failed rybbit.service rybbitweb.service 2> /dev/null
	systemctl restart rybbit.service rybbitweb.service
	systemctl enable rybbit.service rybbitweb.service
	for I in $(seq 90); do
		curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/api/health | grep -qE "200" && \
			curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORTWEB}/login | grep -qE "200" && break
		[ $I -eq 90 ] && echo "rybbit: no answer on ${PORT} or ${PORTWEB}"
		sleep 1
	done
}
startRybbit
# The first account and its organization (the sign-up wizard), then the registration is closed
AUTH=http://127.0.0.1:${PORT}/api/auth
ORIGIN="Origin: https://rybbit.${PRIMARY}"
TOKEN=$(jq -n --arg n "${CLOUDNAME}" --arg e "${EMAIL}" --arg p "${PASSWD}" '{name:$n, email:$e, password:$p}' | \
	curl -s -D - -o /dev/null -H "Content-Type: application/json" -H "$ORIGIN" -d @- $AUTH/sign-up/email | sed -n 's/^set-cookie: \([^;]*session_token=[^;]*\);.*/\1/ip' | head -n 1)
jq -n --arg n "${CLOUDNAME}" '{name:$n, slug:$n}' | \
	curl -s -H "Content-Type: application/json" -H "$ORIGIN" -H "Cookie: $TOKEN" -d @- $AUTH/organization/create | jq -e ".id" > /dev/null || echo "rybbit: admin account failed"
su postgres -c "psql -q -d rybbitdb" << EOF2
UPDATE "user" SET role = 'admin' WHERE email = '${EMAIL}';
EOF2
echo "DISABLE_SIGNUP=true" >> $D/env
startRybbit
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"rybbitdb\", \"dbuser\":\"rybbituser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/rybbit.json
chown admin:admin /disk/admin/modules/_config_/rybbit.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
