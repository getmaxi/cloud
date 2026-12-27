#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset bookorbit##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/bookorbit
M=/usr/local/modules/bookorbit
PORT=8343

systemctl stop bookorbit.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS bookorbitdb;
DROP USER IF EXISTS bookorbituser;
CREATE USER bookorbituser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE bookorbitdb OWNER bookorbituser;
\q
EOF2
su postgres -c "psql -q -d bookorbitdb" << EOF2
CREATE EXTENSION IF NOT EXISTS vector;
CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE EXTENSION IF NOT EXISTS unaccent;
EOF2
rm -rf $D
mkdir -p $D/data $D/books $D/data/covers $D/data/book-dock
TOKEN=$(pwgen -s 40 1)
cat > $D/env << EOF2
NODE_ENV=production
HOME=$D
HOST=127.0.0.1
PORT=${PORT}
APP_URL=https://bookorbit.${PRIMARY}
CLIENT_URL=https://bookorbit.${PRIMARY}
DATABASE_URL=postgres://bookorbituser:${DBPASS}@127.0.0.1:5432/bookorbitdb
JWT_SECRET=$(pwgen -s 48 1)
SETUP_BOOTSTRAP_TOKEN=${TOKEN}
APP_DATA_PATH=$D/data
LIBRARY_BROWSE_ROOT=$D/books
BOOK_DOCK_PATH=$D/data/book-dock
TRUST_PROXY=true
PATH=$M/venv/bin:/usr/local/bin:/usr/bin:/bin
EOF2
chmod 600 $D/env
chown -R admin:admin $D
su admin -c "cd $M && set -a && . $D/env && node dist/scripts/migrate.js" > $D/install.log 2>&1 || echo "bookorbit: migration failed, see $D/install.log"
systemctl reset-failed bookorbit.service 2> /dev/null
systemctl start bookorbit.service
systemctl enable bookorbit.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/api/v1/auth/setup-status | grep -qE "200" && break
	[ $I -eq 60 ] && echo "bookorbit: no answer on ${PORT}"
	sleep 1
done
jq -n --arg n "${CLOUDNAME}" --arg e "${EMAIL}" --arg p "${PASSWD}" '{username:$n, name:$n, email:$e, password:$p}' | \
	curl -s -o $D/signup.log -w '%{http_code}' -H "Content-Type: application/json" -H "X-Setup-Token: ${TOKEN}" -d @- http://127.0.0.1:${PORT}/api/v1/auth/setup | grep -q 20 || echo "bookorbit: admin account failed, see $D/signup.log"
echo "{\"email\":\"${EMAIL}\", \"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\", \"dbname\":\"bookorbitdb\", \"dbuser\":\"bookorbituser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/bookorbit.json
chown admin:admin /disk/admin/modules/_config_/bookorbit.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
