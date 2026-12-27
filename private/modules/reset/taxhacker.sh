#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset taxhacker##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
DBPASS=$(pwgen -s 16 1)
AITOKEN="taxhacker.$(pwgen -s 32 1)"
D=/disk/admin/modules/taxhacker
M=/usr/local/modules/taxhacker
PORT=8350

systemctl stop taxhacker.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS taxhackerdb;
DROP USER IF EXISTS taxhackeruser;
CREATE USER taxhackeruser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE taxhackerdb OWNER taxhackeruser;
\q
EOF2
rm -rf $D
mkdir -p $D/uploads
cat > $D/env << EOF2
NODE_ENV=production
HOME=$D
PORT=${PORT}
BASE_URL=https://taxhacker.${PRIMARY}
SELF_HOSTED_MODE=true
DISABLE_SIGNUP=true
UPLOAD_PATH=$D/uploads
DATABASE_URL=postgresql://taxhackeruser:${DBPASS}@127.0.0.1:5432/taxhackerdb
BETTER_AUTH_SECRET=$(pwgen -s 48 1)
EOF2
chmod 600 $D/env
chown -R admin:admin $D
su admin -c "cd $M && set -a && . $D/env && npx prisma migrate deploy" > $D/install.log 2>&1 || echo "taxhacker: migration failed, see $D/install.log"
# Self hosted mode: one user, no login
systemctl reset-failed taxhacker.service 2> /dev/null
systemctl start taxhacker.service
systemctl enable taxhacker.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/ | grep -qE "200|307|302" && break
	[ $I -eq 60 ] && echo "taxhacker: no answer on ${PORT}"
	sleep 1
done
# Its first page creates the user and its categories: that form is posted here, then the AI provider is completed in the database
URL=http://127.0.0.1:${PORT}/self-hosted
ACTION=$(curl -s $URL | grep -o '$ACTION_ID_[0-9a-f]*' | head -n 1)
curl -s -o /dev/null -H "Origin: http://127.0.0.1:${PORT}" -F "${ACTION}=" -F "default_currency=USD" -F "openai_compatible_api_key=${AITOKEN}" -F "openai_compatible_base_url=http://127.0.0.1:8093/v1" $URL
su postgres -c "psql -q -v ON_ERROR_STOP=1 -d taxhackerdb" << EOF2 || echo "taxhacker: AI provider failed"
INSERT INTO settings (id, user_id, code, name, value) SELECT gen_random_uuid(), user_id, 'openai_compatible_model_name', 'openai_compatible_model_name', '_chat_' FROM settings WHERE code = 'openai_compatible_api_key';
INSERT INTO settings (id, user_id, code, name, value) SELECT gen_random_uuid(), user_id, 'llm_providers', 'llm_providers', 'openai_compatible' FROM settings WHERE code = 'openai_compatible_api_key' ON CONFLICT (user_id, code) DO UPDATE SET value = EXCLUDED.value;
EOF2
[ "$(su postgres -c "psql -tA -d taxhackerdb" << EOF2
SELECT COUNT(*) FROM settings WHERE code = 'openai_compatible_model_name';
EOF2
)" = 1 ] || echo "taxhacker: first page failed"
echo "{\"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/taxhacker.json
chown admin:admin /disk/admin/modules/_config_/taxhacker.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
