#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset gotenberg##################"
D=/disk/admin/modules/gotenberg

systemctl stop gotenberg.service
rm -rf $D
mkdir -p $D/fontconfig
chown -R admin:admin $D
systemctl reset-failed gotenberg.service 2> /dev/null
systemctl start gotenberg.service
systemctl enable gotenberg.service
for I in $(seq 30); do
	[ "$(curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:8255/health)" = "200" ] && break
	[ $I -eq 30 ] && echo "gotenberg: no answer on 8255"
	sleep 1
done
echo "{\"url\":\"http://127.0.0.1:8255\"}" > /disk/admin/modules/_config_/gotenberg.json
chown admin:admin /disk/admin/modules/_config_/gotenberg.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
