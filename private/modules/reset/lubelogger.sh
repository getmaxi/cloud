#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset lubelogger##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/lubelogger
M=/usr/local/modules/lubelogger
PORT=8316

systemctl stop lubelogger.service
rm -rf $D
mkdir -p $D
[ -d $M/data.bak ] && cp -a $M/data.bak $D/data
mkdir -p $D/data/config
# The root user: sha256 of its name and password, as the settings page writes them
sha() { printf "%s" "$1" | sha256sum | cut -d" " -f1; }
cat > $D/data/config/userConfig.json << EOF2
{ "EnableAuth": true, "DisableRegistration": true, "UserNameHash": "$(sha "${CLOUDNAME}")", "UserPasswordHash": "$(sha "${PASSWD}")" }
EOF2
chmod 600 $D/data/config/userConfig.json
chown -R admin:admin $D
systemctl reset-failed lubelogger.service 2> /dev/null
systemctl start lubelogger.service
systemctl enable lubelogger.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/Login | grep -qE "200" && break
	[ $I -eq 120 ] && echo "lubelogger: no answer on ${PORT}"
	sleep 1
done
echo "{\"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/lubelogger.json
chown admin:admin /disk/admin/modules/_config_/lubelogger.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
