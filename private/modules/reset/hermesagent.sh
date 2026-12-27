#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset hermesagent##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
AITOKEN="hermesagent.$(pwgen -s 32 1)"
D=/disk/admin/modules/hermesagent
M=/usr/local/modules/hermesagent
PORT=8383

systemctl stop hermesagent.service
rm -rf $D
mkdir -p $D/home
# public_url: the address behind the proxy, it makes the dashboard ask for the password
# context_length: the model wants 64k at least, /v1/models doesn't say it
cat > $D/home/config.yaml << EOF2
model:
  provider: custom
  default: _chat_
  base_url: http://127.0.0.1:8093/v1
  api_key: ${AITOKEN}
  context_length: 128000
dashboard:
  public_url: https://hermesagent.${PRIMARY}
EOF2
cat > $D/env << EOF2
HERMES_DASHBOARD_BASIC_AUTH_USERNAME=${CLOUDNAME}
HERMES_DASHBOARD_BASIC_AUTH_PASSWORD=${PASSWD}
HERMES_DASHBOARD_BASIC_AUTH_SECRET=$(pwgen -s 48 1)
EOF2
chmod 600 $D/env $D/home/config.yaml
chown -R admin:admin $D
echo "{\"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/hermesagent.json
chown admin:admin /disk/admin/modules/_config_/hermesagent.json
systemctl reset-failed hermesagent.service 2> /dev/null
systemctl start hermesagent.service
systemctl enable hermesagent.service
for I in $(seq 90); do
	curl -s -o /dev/null -w "%{http_code}" -H "Host: hermesagent.${PRIMARY}" http://127.0.0.1:${PORT}/login | grep -qE "200" && break
	[ $I -eq 90 ] && echo "hermesagent: no answer on ${PORT}"
	sleep 1
done
jq -n --arg n "${CLOUDNAME}" --arg p "${PASSWD}" '{provider:"basic", username:$n, password:$p, next:"/"}' | \
	curl -s -o /dev/null -w "%{http_code}" -H "Host: hermesagent.${PRIMARY}" -H "Origin: https://hermesagent.${PRIMARY}" -H "Content-Type: application/json" -d @- http://127.0.0.1:${PORT}/auth/password-login | grep -q 200 || echo "hermesagent: admin account failed"

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
