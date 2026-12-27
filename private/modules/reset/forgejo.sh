#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset forgejo##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/forgejo
M=/usr/local/modules/forgejo
PORT=8306

systemctl stop forgejo.service
rm -rf $D
mkdir -p $D
cat > $D/app.ini << EOF2
APP_NAME = Forgejo of ${CLOUDNAME}
RUN_USER = admin
RUN_MODE = prod
WORK_PATH = $D

[server]
PROTOCOL = http
HTTP_ADDR = 127.0.0.1
HTTP_PORT = ${PORT}
ROOT_URL = https://forgejo.${PRIMARY}/
DISABLE_SSH = true
OFFLINE_MODE = true

[database]
DB_TYPE = sqlite3
PATH = $D/data/forgejo.db

[security]
INSTALL_LOCK = true

[service]
DISABLE_REGISTRATION = true

[log]
MODE = console
LEVEL = warn
EOF2
chown -R admin:admin $D
cd $D
su admin -c "$M/forgejo --config $D/app.ini --work-path $D migrate" > /dev/null
su admin -c "$M/forgejo --config $D/app.ini --work-path $D admin user create --admin --username '${CLOUDNAME}' --password '${PASSWD}' --email '${EMAIL}' --must-change-password=false" || echo "forgejo: admin account failed"
systemctl reset-failed forgejo.service 2> /dev/null
systemctl start forgejo.service
systemctl enable forgejo.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/api/healthz | grep -qE "200" && break
	[ $I -eq 120 ] && echo "forgejo: no answer on ${PORT}"
	sleep 1
done
echo "{\"email\":\"${EMAIL}\", \"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/forgejo.json
chown admin:admin /disk/admin/modules/_config_/forgejo.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
