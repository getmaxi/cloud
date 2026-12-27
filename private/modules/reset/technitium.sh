#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset technitium##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/technitium
PORT=8317

systemctl stop technitium.service
rm -rf $D
mkdir -p $D/config $D/logs
# Read at the first start only. DNS on 127.0.0.1:5336: the port 53 belongs to the DNS filter of the box
cat > $D/env << EOF2
DNS_SERVER_DOMAIN=technitium.${PRIMARY}
DNS_SERVER_ADMIN_PASSWORD=${PASSWD}
DNS_SERVER_WEB_SERVICE_LOCAL_ADDRESSES=127.0.0.1
DNS_SERVER_WEB_SERVICE_HTTP_PORT=${PORT}
DNS_SERVER_WEB_SERVICE_ENABLE_HTTPS=false
DNS_SERVER_LOG_FOLDER_PATH=$D/logs
DNS_SERVER_LOG_MAX_LOG_FILE_DAYS=7
DNS_SERVER_RECURSION=AllowOnlyForPrivateNetworks
EOF2
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed technitium.service 2> /dev/null
systemctl start technitium.service
systemctl enable technitium.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/ | grep -qE "200" && break
	[ $I -eq 120 ] && echo "technitium: no answer on ${PORT}"
	sleep 1
done
TOKEN=$(curl -s --data-urlencode "user=admin" --data-urlencode "pass=${PASSWD}" http://127.0.0.1:${PORT}/api/user/login | jq -r ".token // empty")
curl -s -H "Authorization: Bearer ${TOKEN}" --data-urlencode "token=${TOKEN}" --data-urlencode "dnsServerLocalEndPoints=127.0.0.1:5336" http://127.0.0.1:${PORT}/api/settings/set | \
	jq -e '.status == "ok"' > /dev/null || echo "technitium: settings failed"
echo "{\"username\":\"admin\", \"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/technitium.json
chown admin:admin /disk/admin/modules/_config_/technitium.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
