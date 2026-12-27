#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset vikunja##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/vikunja
M=/usr/local/modules/vikunja
PORT=8310

systemctl stop vikunja.service
rm -rf $D
mkdir -p $D/files
cat > $D/env << EOF2
VIKUNJA_SERVICE_INTERFACE=127.0.0.1:${PORT}
VIKUNJA_SERVICE_PUBLICURL=https://vikunja.${PRIMARY}/
VIKUNJA_SERVICE_SECRET=$(pwgen -s 64 1)
VIKUNJA_SERVICE_ENABLEREGISTRATION=false
VIKUNJA_DATABASE_TYPE=sqlite
VIKUNJA_DATABASE_PATH=$D/vikunja.db
VIKUNJA_FILES_BASEPATH=$D/files
VIKUNJA_LOG_PATH=$D/logs
VIKUNJA_MAILER_ENABLED=true
VIKUNJA_MAILER_HOST=127.0.0.1
VIKUNJA_MAILER_PORT=25
VIKUNJA_MAILER_FROMEMAIL=vikunja@${PRIMARY}
VIKUNJA_MAILER_SKIPTLSVERIFY=true
EOF2
chmod 600 $D/env
chown -R admin:admin $D
su admin -c "cd $D && set -a && . ./env && VIKUNJA_MAILER_ENABLED=false $M/vikunja user create -u '${CLOUDNAME}' -e '${EMAIL}' -p '${PASSWD}'" > $D/create.log 2>&1 || echo "vikunja: admin account failed, see $D/create.log"
systemctl reset-failed vikunja.service 2> /dev/null
systemctl start vikunja.service
systemctl enable vikunja.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/api/v1/info | grep -qE "200" && break
	[ $I -eq 120 ] && echo "vikunja: no answer on ${PORT}"
	sleep 1
done
echo "{\"email\":\"${EMAIL}\", \"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/vikunja.json
chown admin:admin /disk/admin/modules/_config_/vikunja.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
