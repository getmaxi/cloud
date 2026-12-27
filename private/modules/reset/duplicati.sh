#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset duplicati##################"
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/duplicati
PORT=8319

systemctl stop duplicati.service
rm -rf $D
mkdir -p $D/data
# Duplicati refuses a data folder that others can read
chmod 700 $D/data
cat > $D/env << EOF2
DUPLICATI__WEBSERVICE_PASSWORD=${PASSWD}
SETTINGS_ENCRYPTION_KEY=$(pwgen -s 32 1)
EOF2
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed duplicati.service 2> /dev/null
systemctl start duplicati.service
systemctl enable duplicati.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/login.html | grep -qE "200|30." && break
	[ $I -eq 120 ] && echo "duplicati: no answer on ${PORT}"
	sleep 1
done
echo "{\"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/duplicati.json
chown admin:admin /disk/admin/modules/_config_/duplicati.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
