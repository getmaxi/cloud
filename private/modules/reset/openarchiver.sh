#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset openarchiver##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
MEILI=$(jq -r ".key" /disk/admin/modules/_config_/meilisearch.json)
D=/disk/admin/modules/openarchiver
M=/usr/local/modules/openarchiver
PORT=8385
PORTWEB=8386
SERVICES="openarchiver openarchiverweb openarchiveringestion openarchiverindexing openarchiverscheduler"

systemctl stop $SERVICES
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS openarchiverdb;
DROP USER IF EXISTS openarchiveruser;
CREATE USER openarchiveruser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE openarchiverdb OWNER openarchiveruser;
\q
EOF2
systemctl start meilisearch.service
for I in $(seq 30); do
	curl -s -o /dev/null http://127.0.0.1:7700/health && break
	sleep 1
done
curl -s -o /dev/null -X DELETE -H "Authorization: Bearer ${MEILI}" http://127.0.0.1:7700/indexes/emails
rm -rf $D
mkdir -p $D/data
# STORAGE_ENCRYPTION_KEY encrypts the archived mails, ENCRYPTION_KEY the passwords of the mailboxes
cat > $D/env << EOF2
NODE_ENV=production
PORT_BACKEND=${PORT}
PORT_FRONTEND=${PORTWEB}
APP_URL=https://openarchiver.${PRIMARY}
ORIGIN=https://openarchiver.${PRIMARY}
SYNC_FREQUENCY="* * * * *"
DATABASE_URL=postgresql://openarchiveruser:${DBPASS}@127.0.0.1:5432/openarchiverdb
MEILI_HOST=http://127.0.0.1:7700
MEILI_MASTER_KEY=${MEILI}
INGESTION_WORKER_CONCURRENCY=2
INDEXING_WORKER_CONCURRENCY=2
REDIS_HOST=127.0.0.1
REDIS_PORT=6379
REDIS_TLS_ENABLED=false
STORAGE_TYPE=local
STORAGE_LOCAL_ROOT_PATH=$D/data
STORAGE_ENCRYPTION_KEY=$(openssl rand -hex 32)
BODY_SIZE_LIMIT=100M
ENABLE_DELETION=true
RATE_LIMIT_WINDOW_MS=60000
RATE_LIMIT_MAX_REQUESTS=300
JWT_SECRET=$(pwgen -s 48 1)
JWT_EXPIRES_IN=7d
ENCRYPTION_KEY=$(openssl rand -hex 32)
EOF2
chmod 600 $D/env
chown -R admin:admin $D
(cd $M/packages/backend && set -a && . $D/env && node dist/database/migrate.js > $D/migrate.log 2>&1) || echo "openarchiver: migration failed, see $D/migrate.log"
systemctl reset-failed $SERVICES 2> /dev/null
systemctl start $SERVICES
systemctl enable $SERVICES
for I in $(seq 90); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/v1/auth/status | grep -qE "200" && \
		curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORTWEB}/signin | grep -qE "200|30." && break
	[ $I -eq 90 ] && echo "openarchiver: no answer on ${PORT} or ${PORTWEB}"
	sleep 1
done
# The first account is the administrator, the setup page is closed after it
jq -n --arg n "${CLOUDNAME}" --arg e "${EMAIL}" --arg p "${PASSWD}" '{first_name:$n, last_name:"Admin", email:$e, password:$p}' | \
	curl -s -o /dev/null -w "%{http_code}" -H "Content-Type: application/json" -d @- http://127.0.0.1:${PORT}/v1/auth/setup | grep -qE "20." || echo "openarchiver: admin account failed"
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"openarchiverdb\", \"dbuser\":\"openarchiveruser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/openarchiver.json
chown admin:admin /disk/admin/modules/_config_/openarchiver.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
