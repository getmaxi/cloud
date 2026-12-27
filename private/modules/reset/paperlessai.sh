#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset paperlessai##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PASSWD=$(pwgen -s -c -n 16 1)
AITOKEN="paperlessai.$(pwgen -s 32 1)"
D=/disk/admin/modules/paperlessai
PORT=8355

systemctl stop paperlessai.service
rm -rf $D
mkdir -p $D/data
cat > $D/env << EOF2
NODE_ENV=production
HOME=$D
HOST=127.0.0.1
PAPERLESS_AI_HOST=127.0.0.1
PAPERLESS_AI_PORT=${PORT}
PAPERLESS_AI_DATA_DIR=$D/data
EOF2
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed paperlessai.service 2> /dev/null
systemctl start paperlessai.service
systemctl enable paperlessai.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/login | grep -qE "200" && break
	[ $I -eq 60 ] && echo "paperlessai: no answer on ${PORT}"
	sleep 1
done
# Its own archive of documents, without Paperless-ngx
jq -n --arg n "${CLOUDNAME}" --arg p "${PASSWD}" --arg t "${AITOKEN}" '{username:$n, password:$p, force:true, config:{archive:{mode:"builtin"}, ai:{provider:"custom", custom:{baseUrl:"http://127.0.0.1:8093/v1", apiKey:$t, model:"_chat_"}}}}' | \
	curl -s -o $D/signup.log -w '%{http_code}' -H "Content-Type: application/json" -d @- http://127.0.0.1:${PORT}/api/setup | grep -q 20 || echo "paperlessai: admin account failed, see $D/signup.log"
echo "{\"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/paperlessai.json
chown admin:admin /disk/admin/modules/_config_/paperlessai.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
