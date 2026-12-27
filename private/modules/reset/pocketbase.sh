#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset pocketbase##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/pocketbase
PORT=8300

systemctl stop pocketbase.service
rm -rf $D
mkdir -p $D/data $D/public $D/hooks $D/migrations
chown -R admin:admin $D
su admin -c "pocketbase superuser upsert '${EMAIL}' '${PASSWD}' --dir $D/data --migrationsDir $D/migrations --hooksDir $D/hooks" > /dev/null || echo "pocketbase: admin account failed"
systemctl reset-failed pocketbase.service 2> /dev/null
systemctl start pocketbase.service
systemctl enable pocketbase.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/api/health | grep -qE "200" && break
	[ $I -eq 120 ] && echo "pocketbase: no answer on ${PORT}"
	sleep 1
done
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/pocketbase.json
chown admin:admin /disk/admin/modules/_config_/pocketbase.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
