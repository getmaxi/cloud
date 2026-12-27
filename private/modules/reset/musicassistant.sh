#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset musicassistant##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
PASSWD=$(pwgen -s -c -n 16 1)
AITOKEN="musicassistant.$(pwgen -s 32 1)"
D=/disk/admin/modules/musicassistant
PORT=8358

systemctl stop musicassistant.service
rm -rf $D
mkdir -p $D/data $D/cache
# The web server only for Apache; the players of the house read the music on port 8370 (8097 is used on the box)
cat > $D/data/settings.json << EOF2
{"core":{"webserver":{"domain":"webserver","values":{"bind_ip":"127.0.0.1","bind_port":${PORT},"base_url":"https://musicassistant.${PRIMARY}"}},"streams":{"domain":"streams","values":{"bind_port":8370}}}}
EOF2
chown -R admin:admin $D
systemctl reset-failed musicassistant.service 2> /dev/null
systemctl start musicassistant.service
systemctl enable musicassistant.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/setup | grep -qE "200|302|307" && break
	[ $I -eq 120 ] && echo "musicassistant: no answer on ${PORT}"
	sleep 1
done
jq -n --arg n "${CLOUDNAME}" --arg p "${PASSWD}" '{username:$n, password:$p, display_name:$n}' | \
	curl -s -o $D/signup.log -w '%{http_code}' -H "Content-Type: application/json" -d @- http://127.0.0.1:${PORT}/setup | grep -q 200 || echo "musicassistant: admin account failed, see $D/signup.log"
# aiToken is needed first: the setup of the plugin of the AI lists its models
echo "{\"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/musicassistant.json
chown admin:admin /disk/admin/modules/_config_/musicassistant.json
TOKEN=$(jq -r ".token // empty" $D/signup.log)
api() {
	curl -s -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d @- http://127.0.0.1:${PORT}/api | tee -a $D/ai.log
}
FLOW=$(echo '{"command":"config/providers/setup", "args":{"provider_domain":"openai_compatible"}}' | api | jq -r '.flow_id // empty')
submit() {
	jq --arg f "$FLOW" '{command:"config/flows/submit", args:{flow_id:$f, values:.}}' | api
}
echo '{"service":"custom"}' | submit > /dev/null
jq -n --arg t "${AITOKEN}" '{base_url:"http://127.0.0.1:8093/v1", api_key:$t}' | submit > /dev/null
echo '{"models":["_chat_"]}' | submit | jq -e '.type == "finish"' > /dev/null || echo "musicassistant: AI provider failed, see $D/ai.log"
chmod 600 $D/ai.log

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
