#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset dagu##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PASSWD=$(pwgen -s -c -n 16 1)
AITOKEN="dagu.$(pwgen -s 32 1)"
D=/disk/admin/modules/dagu
PORT=8311

systemctl stop dagu.service
rm -rf $D
mkdir -p $D/dags
cat > $D/env << EOF2
DAGU_HOME=$D
DAGU_HOST=127.0.0.1
DAGU_PORT=${PORT}
DAGU_DAGS_DIR=$D/dags
DAGU_COORDINATOR_ENABLED=false
DAGU_AUTH_MODE=builtin
DAGU_AUTH_TOKEN_SECRET=$(pwgen -s 64 1)
DAGU_AUTH_BUILTIN_INITIAL_ADMIN_USERNAME=${CLOUDNAME}
DAGU_AUTH_BUILTIN_INITIAL_ADMIN_PASSWORD=${PASSWD}
EOF2
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed dagu.service 2> /dev/null
systemctl start dagu.service
systemctl enable dagu.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/api/v1/health | grep -qE "200" && break
	[ $I -eq 120 ] && echo "dagu: no answer on ${PORT}"
	sleep 1
done
# AI provider for the steps that ask a model
URL=http://127.0.0.1:${PORT}/api/v1
TOKEN=$(jq -n --arg n "${CLOUDNAME}" --arg p "${PASSWD}" '{username:$n, password:$p}' | curl -s -H "Content-Type: application/json" -d @- $URL/auth/login | jq -r '.token')
jq -n --arg t "${AITOKEN}" '{name:"maxi", provider:"model", preset:"custom", protocols:{"openai-chat":{baseUrl:"http://127.0.0.1:8093/v1", auth:"bearer"}}, allowedModels:["_chat_"], key:$t}' | \
	curl -s -o $D/ai.log -w "%{http_code}" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d @- $URL/connections | grep -q 201 || echo "dagu: AI provider failed, see $D/ai.log"
echo "{\"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/dagu.json
chown admin:admin /disk/admin/modules/_config_/dagu.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
