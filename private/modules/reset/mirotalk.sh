#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset mirotalk##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
PASSWD=$(pwgen -s -c -n 16 1)
AITOKEN="mirotalk.$(pwgen -s 32 1)"
D=/disk/admin/modules/mirotalk
M=/usr/local/modules/mirotalk
PORT=8345

systemctl stop mirotalk.service
rm -rf $D
mkdir -p $D
sed -E '/^(NODE_ENV|HOST|PORT|TRUST_PROXY|JWT_KEY|SESSION_SECRET|API_KEY_SECRET|HOST_PROTECTED|HOST_USER_AUTH|HOST_USERS|LOGS_DEBUG|STATS_ENABLED|NGROK_ENABLED|SENTRY_ENABLED|CHATGPT_ENABLED|CHATGPT_BASE_PATH|CHATGPT_APIKEY|CHATGPT_MODEL)=/d' $M/.env.template > $D/env
cat >> $D/env << EOF2
NODE_ENV=production
HOST=mirotalk.${PRIMARY}
PORT=${PORT}
TRUST_PROXY=true
JWT_KEY=$(pwgen -s 40 1)
SESSION_SECRET=$(pwgen -s 40 1)
API_KEY_SECRET=$(pwgen -s 40 1)
HOST_PROTECTED=true
HOST_USER_AUTH=true
HOST_USERS="${CLOUDNAME}:${PASSWD}:${CLOUDNAME}:*"
LOGS_DEBUG=false
STATS_ENABLED=false
NGROK_ENABLED=false
SENTRY_ENABLED=false
CHATGPT_ENABLED=true
CHATGPT_BASE_PATH=http://127.0.0.1:8093/v1
CHATGPT_APIKEY=${AITOKEN}
CHATGPT_MODEL=_chat_
EOF2
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed mirotalk.service 2> /dev/null
systemctl start mirotalk.service
systemctl enable mirotalk.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/login | grep -qE "200" && break
	[ $I -eq 60 ] && echo "mirotalk: no answer on ${PORT}"
	sleep 1
done
echo "{\"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/mirotalk.json
chown admin:admin /disk/admin/modules/_config_/mirotalk.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
