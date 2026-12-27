#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset windmill##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
AITOKEN="windmill.$(pwgen -s 32 1)"
D=/disk/admin/modules/windmill
PORT=8368

systemctl stop windmill.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS windmilldb;
-- Together: windmilluser gave the memberships of the two others
DROP ROLE IF EXISTS windmill_admin, windmill_user, windmilluser;
CREATE USER windmilluser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE windmilldb OWNER windmilluser;
\q
EOF2
su postgres -c "psql -q" << EOF2
CREATE ROLE windmill_user;
CREATE ROLE windmill_admin WITH BYPASSRLS;
GRANT windmill_user TO windmill_admin;
GRANT windmill_admin TO windmilluser WITH ADMIN OPTION;
GRANT windmill_user TO windmilluser WITH ADMIN OPTION;
EOF2
rm -rf $D
mkdir -p $D/tmp
cat > $D/env << EOF2
HOME=$D
DATABASE_URL=postgresql://windmilluser:${DBPASS}@127.0.0.1:5432/windmilldb
MODE=standalone
SERVER_BIND_ADDR=127.0.0.1
PORT=${PORT}
BASE_URL=https://windmill.${PRIMARY}
NUM_WORKERS=1
DISABLE_NSJAIL=true
DISABLE_STATS=true
RUST_LOG=warn
BUN_PATH=/usr/local/bin/bun
DENO_PATH=/usr/local/bin/deno
NODE_BIN_PATH=/usr/local/bin/node
UV_PATH=/usr/local/modules/windmill/bin/uv
ALLOW_PRIVATE_AI_BASE_URLS=127.0.0.1:8093
EOF2
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed windmill.service 2> /dev/null
systemctl start windmill.service
systemctl enable windmill.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/api/version | grep -qE "200" && break
	[ $I -eq 120 ] && echo "windmill: no answer on ${PORT}"
	sleep 1
done
# Its open source version has no call to create a user or change a password: the default admin@windmill.dev becomes the admin of the
# box in the database
HASH=$(php -r 'echo password_hash($argv[1], PASSWORD_ARGON2ID, ["memory_cost" => 19456, "time_cost" => 2, "threads" => 1]);' "${PASSWD}")
su postgres -c "psql -q -d windmilldb" << EOF2
UPDATE password SET email = '${EMAIL}', password_hash = '${HASH}', name = '${CLOUDNAME}' WHERE email = 'admin@windmill.dev';
UPDATE usr SET email = '${EMAIL}' WHERE email = 'admin@windmill.dev';
DELETE FROM token WHERE email = 'admin@windmill.dev';
EOF2
URL=http://127.0.0.1:${PORT}/api
TOKEN=$(jq -n --arg e "${EMAIL}" --arg p "${PASSWD}" '{email:$e, password:$p}' | curl -s -H "Content-Type: application/json" -d @- $URL/auth/login)
jq -n --arg n "${CLOUDNAME}" '{id:"main", name:$n}' | \
	curl -sf -o /dev/null -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d @- $URL/workspaces/create || echo "windmill: workspace failed"
# AI provider of the workspace: a resource and the settings that name it
jq -n --arg t "${AITOKEN}" '{path:"f/ai/maxi", resource_type:"customai", description:"mAxI", value:{base_url:"http://127.0.0.1:8093/v1", api_key:$t}}' | \
	curl -sf -o /dev/null -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d @- $URL/w/main/resources/create || echo "windmill: AI resource failed"
jq -n '{providers:{customai:{resource_path:"f/ai/maxi", models:["_chat_"]}}, default_model:{provider:"customai", model:"_chat_"}, metadata_model:{provider:"customai", model:"_chat_"}}' | \
	curl -sf -o /dev/null -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d @- $URL/w/main/workspaces/edit_copilot_config || echo "windmill: AI provider failed"
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"windmilldb\", \"dbuser\":\"windmilluser\", \"dbpass\":\"${DBPASS}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/windmill.json
chown admin:admin /disk/admin/modules/_config_/windmill.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
