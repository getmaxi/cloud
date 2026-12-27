#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset postiz##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
AITOKEN="postiz.$(pwgen -s 32 1)"
D=/disk/admin/modules/postiz
M=/usr/local/modules/postiz
PORT=8405
PORTAPI=8404
SERVICES="postiztemporal postiz postizworker postizweb"

systemctl stop $SERVICES
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS postizdb;
DROP USER IF EXISTS postizuser;
CREATE USER postizuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE postizdb OWNER postizuser;
\q
EOF2
rm -rf $D
mkdir -p $D/uploads $D/nextcache $D/temporal/config
redis-cli -n 42 flushdb > /dev/null
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"postizdb\", \"dbuser\":\"postizuser\", \"dbpass\":\"${DBPASS}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/postiz.json
cat > $D/env << EOF2
HOME=$D
NODE_ENV=production
NEXT_TELEMETRY_DISABLED=1
MAIN_URL=https://postiz.${PRIMARY}
FRONTEND_URL=https://postiz.${PRIMARY}
NEXT_PUBLIC_BACKEND_URL=https://postiz.${PRIMARY}/api
BACKEND_INTERNAL_URL=http://127.0.0.1:${PORTAPI}
PORT=${PORTAPI}
ORCHESTRATOR_PORT=8406
DATABASE_URL=postgresql://postizuser:${DBPASS}@127.0.0.1:5432/postizdb
REDIS_URL=redis://127.0.0.1:6379/42
JWT_SECRET=$(pwgen -s 48 1)
IS_GENERAL=true
DISABLE_REGISTRATION=true
TEMPORAL_ADDRESS=127.0.0.1:7233
STORAGE_PROVIDER=local
UPLOAD_DIRECTORY=$D/uploads
NEXT_PUBLIC_UPLOAD_DIRECTORY=/uploads
API_LIMIT=30
OPENAI_API_KEY=${AITOKEN}
OPENAI_BASE_URL=http://127.0.0.1:8093/v1
OPENAI_MODEL=_chat_
EOF2
# Temporal keeps the scheduled posts, in sqlite
STORE='      sql:
        pluginName: sqlite
        databaseName: "'$D/temporal'/NAME.db"
        connectAddr: localhost
        connectProtocol: tcp
        connectAttributes:
          cache: private
          setup: true
          journal_mode: wal
          synchronous: 2
        maxConns: 1
        maxIdleConns: 1
        maxConnLifetime: 1h'
cat > $D/temporal/config/box.yaml << EOF2
log:
  stdout: true
  level: warn
persistence:
  defaultStore: default
  visibilityStore: visibility
  numHistoryShards: 1
  datastores:
    default:
$(echo "$STORE" | sed "s/NAME/default/")
    visibility:
$(echo "$STORE" | sed "s/NAME/visibility/")
global:
  membership:
    maxJoinDuration: 30s
    broadcastAddress: 127.0.0.1
services:
  frontend:
    rpc:
      grpcPort: 7233
      membershipPort: 6933
      bindOnLocalHost: true
      httpPort: 7243
  matching:
    rpc:
      grpcPort: 7235
      membershipPort: 6935
      bindOnLocalHost: true
  history:
    rpc:
      grpcPort: 7234
      membershipPort: 6934
      bindOnLocalHost: true
  worker:
    rpc:
      grpcPort: 7239
      membershipPort: 6939
      bindOnLocalHost: true
clusterMetadata:
  enableGlobalNamespace: false
  failoverVersionIncrement: 10
  masterClusterName: active
  currentClusterName: active
  clusterInformation:
    active:
      enabled: true
      initialFailoverVersion: 1
      rpcName: frontend
      rpcAddress: 127.0.0.1:7233
      httpAddress: 127.0.0.1:7243
dcRedirectionPolicy:
  policy: noop
EOF2
chown -R admin:admin $D
chmod 600 $D/env
PGPASSWORD="$DBPASS" psql -q -v ON_ERROR_STOP=1 -h 127.0.0.1 -U postizuser -d postizdb -f $M/schema.sql > $D/migrate.log 2>&1 || echo "postiz: database failed, see $D/migrate.log"
systemctl reset-failed $SERVICES 2> /dev/null
systemctl start postiztemporal.service
for I in $(seq 60); do
	curl -s -H "Content-Type: application/json" -d '{"namespace":"default","workflowExecutionRetentionPeriod":"259200s"}' http://127.0.0.1:7243/api/v1/namespaces > /dev/null
	curl -s http://127.0.0.1:7243/api/v1/namespaces/default | grep -q '"namespaceInfo"' && break
	[ $I -eq 60 ] && echo "postiz: no namespace in temporal"
	sleep 1
done
systemctl start postiz.service
for I in $(seq 120); do
	curl -s http://127.0.0.1:${PORTAPI}/auth/can-register | grep -q '"register":true' && break
	[ $I -eq 120 ] && echo "postiz: no answer on ${PORTAPI}"
	sleep 1
done
# The first account, then the registration is closed
jq -n --arg n "${CLOUDNAME}" --arg e "${EMAIL}" --arg p "${PASSWD}" '{provider:"LOCAL", email:$e, password:$p, company:$n, providerToken:""}' | \
	curl -s -o $D/register.log -w "%{http_code}" -H "Content-Type: application/json" -d @- http://127.0.0.1:${PORTAPI}/auth/register | grep -q "200" && rm -f $D/register.log || echo "postiz: admin account failed: $(head -c 300 $D/register.log)"
systemctl start $SERVICES
systemctl enable $SERVICES
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/auth/login | grep -q "200" && break
	[ $I -eq 60 ] && echo "postiz: no answer on ${PORT}"
	sleep 1
done
chown admin:admin /disk/admin/modules/_config_/postiz.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
