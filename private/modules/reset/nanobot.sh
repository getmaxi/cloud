#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset nanobot##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
PASSWD=$(pwgen -s -c -n 16 1)
AITOKEN="nanobot.$(pwgen -s 32 1)"
D=/disk/admin/modules/nanobot
PORT=8377

systemctl stop nanobot.service
rm -rf $D
mkdir -p $D/workspace
# The web interface trusts the Remote-User header of mod_app (the admin only)
cat > $D/config.json << EOF2
{
	"agents": { "defaults": { "workspace": "$D/workspace", "provider": "custom", "model": "_chat_" } },
	"providers": { "custom": { "displayName": "mAxI", "apiKey": "${AITOKEN}", "apiBase": "http://127.0.0.1:8093/v1" } },
	"channels": {
		"websocket": {
			"enabled": true,
			"host": "127.0.0.1",
			"port": ${PORT},
			"publicWsUrl": "wss://nanobot.${PRIMARY}/",
			"tokenIssueSecret": "${PASSWD}",
			"websocketRequiresToken": true,
			"trustedProxyAuth": {
				"trustedPeerCidrs": ["127.0.0.1/32"],
				"assertionHeader": "Remote-User"
			}
		}
	}
}
EOF2
chmod 600 $D/config.json
chown -R admin:admin $D
systemctl reset-failed nanobot.service 2> /dev/null
systemctl start nanobot.service
systemctl enable nanobot.service
for I in $(seq 90); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/ | grep -qE "200" && break
	[ $I -eq 90 ] && echo "nanobot: no answer on ${PORT}"
	sleep 1
done
echo "{\"password\":\"${PASSWD}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/nanobot.json
chown admin:admin /disk/admin/modules/_config_/nanobot.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
