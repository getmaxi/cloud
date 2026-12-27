#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset libredesk##################"
PASSWD="$(pwgen -s -c -n 15 1)-"
DBPASS=$(pwgen -s 16 1)
AITOKEN="libredesk.$(pwgen -s 32 1)"
D=/disk/admin/modules/libredesk
M=/usr/local/modules/libredesk
PORT=8315

# It wants a special character
systemctl stop libredesk.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS libredeskdb;
DROP USER IF EXISTS libredeskuser;
CREATE USER libredeskuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE libredeskdb OWNER libredeskuser;
\q
EOF2
rm -rf $D
mkdir -p $D/uploads
sed -e "s|^log_level = .*|log_level = \"warn\"|" -e "s|^env = .*|env = \"prod\"|" -e "s|^check_updates = .*|check_updates = false|" \
	-e "s|^encryption_key = .*|encryption_key = \"$(openssl rand -hex 16)\"|" -e "s|^address = \"0.0.0.0:9000\"|address = \"127.0.0.1:${PORT}\"|" \
	-e "s|^upload_path = .*|upload_path = \"$D/uploads\"|" $M/config.sample.toml > $D/config.toml
cat > $D/env << EOF2
LIBREDESK_DB__HOST=127.0.0.1
LIBREDESK_DB__PORT=5432
LIBREDESK_DB__USER=libredeskuser
LIBREDESK_DB__PASSWORD=${DBPASS}
LIBREDESK_DB__DATABASE=libredeskdb
LIBREDESK_DB__SSL_MODE=disable
LIBREDESK_REDIS__ADDRESS=127.0.0.1:6379
LIBREDESK_REDIS__DB=16
EOF2
chmod 600 $D/config.toml
chmod 600 $D/env
chown -R admin:admin $D
su admin -c "cd $D && set -a && . ./env && LIBREDESK_SYSTEM_USER_PASSWORD='${PASSWD}' $M/libredesk --config $D/config.toml --install --yes && $M/libredesk --config $D/config.toml --upgrade --yes" > $D/install.log 2>&1 || echo "libredesk: install failed, see $D/install.log"
systemctl reset-failed libredesk.service 2> /dev/null
systemctl start libredesk.service
systemctl enable libredesk.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/health | grep -qE "200" && break
	[ $I -eq 120 ] && echo "libredesk: no answer on ${PORT}"
	sleep 1
done
# AI provider, through a session of the admin. Its cookies are for https only: given by hand
URL=http://127.0.0.1:${PORT}/api/v1
jarCookies() {
	sed 's/^#HttpOnly_//' $D/cookies | awk 'NF >= 7 {printf "%s=%s; ", $6, $7}'
}
jq -n --arg p "${PASSWD}" '{email:"System", password:$p}' | \
	curl -s -o /dev/null -c $D/cookies -H "Content-Type: application/json" -d @- $URL/auth/login
CSRF=$(awk '$6 == "csrf_token" {print $7}' $D/cookies)
jq -n --arg t "${AITOKEN}" '{base_url:"http://127.0.0.1:8093/v1", api_key:$t, model:"_chat_", max_tokens:2048}' | \
	curl -sf -o /dev/null -X PUT -H "Cookie: $(jarCookies)" -H "X-CSRFTOKEN: ${CSRF}" -H "Content-Type: application/json" -d @- $URL/ai/config/completion || echo "libredesk: AI provider failed"
rm $D/cookies
echo "{\"username\":\"System\", \"password\":\"${PASSWD}\", \"dbname\":\"libredeskdb\", \"dbuser\":\"libredeskuser\", \"dbpass\":\"${DBPASS}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/libredesk.json
chown admin:admin /disk/admin/modules/_config_/libredesk.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
