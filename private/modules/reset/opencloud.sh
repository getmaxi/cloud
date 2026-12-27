#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset opencloud##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/opencloud
M=/usr/local/modules/opencloud
PORT=8320

systemctl stop opencloud.service
rm -rf $D
mkdir -p $D/config $D/data
# Its own 9100 and 9234 are the ones of prometheus and clickhouse
cat > $D/env << EOF2
OC_CONFIG_DIR=$D/config
OC_BASE_DATA_PATH=$D/data
OC_URL=https://opencloud.${PRIMARY}
PROXY_HTTP_ADDR=127.0.0.1:${PORT}
PROXY_TLS=false
NATS_DEBUG_ADDR=127.0.0.1:8419
WEB_HTTP_ADDR=127.0.0.1:8420
OC_INSECURE=true
OC_LOG_LEVEL=error
EOF2
chmod 600 $D/env
chown -R admin:admin $D
su admin -c "cd $D && set -a && . ./env && $M/opencloud init --insecure true --admin-password '${PASSWD}'" > /dev/null || echo "opencloud: init failed"
systemctl reset-failed opencloud.service 2> /dev/null
systemctl start opencloud.service
systemctl enable opencloud.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/.well-known/openid-configuration | grep -qE "200" && break
	[ $I -eq 120 ] && echo "opencloud: no answer on ${PORT}"
	sleep 1
done
echo "{\"username\":\"admin\", \"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/opencloud.json
chown admin:admin /disk/admin/modules/_config_/opencloud.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
