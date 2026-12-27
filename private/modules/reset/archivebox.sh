#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset archivebox##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/archivebox
M=/usr/local/modules/archivebox
PORT=8326

systemctl stop archivebox.service
rm -rf $D
mkdir -p $D/data
cat > $D/env << EOF2
HOME=$D
PATH=$M/bin:$M/node/node_modules/.bin:/usr/local/bin:/usr/bin:/bin
DATA_DIR=$D/data
BIND_ADDR=127.0.0.1:${PORT}
BASE_URL=https://archivebox.${PRIMARY}
SERVER_SECURITY_MODE=safe-onedomain-nojsreplay
ALLOWED_HOSTS=*
CSRF_TRUSTED_ORIGINS=https://archivebox.${PRIMARY}
PUBLIC_INDEX=False
PUBLIC_SNAPSHOTS=False
PUBLIC_ADD_VIEW=False
SEARCH_BACKEND_ENGINE=ripgrep
SONIC_ENABLED=False
SEARCH_BACKEND_SONIC_ENABLED=False
CHROME_BINARY=/usr/bin/chromium
EOF2
chmod 600 $D/env
chown -R admin:admin $D
su admin -c "cd $D/data && set -a && . $D/env && ADMIN_USERNAME='${CLOUDNAME}' ADMIN_PASSWORD='${PASSWD}' $M/bin/archivebox init" > $D/install.log 2>&1 || echo "archivebox: install failed, see $D/install.log"
systemctl reset-failed archivebox.service 2> /dev/null
systemctl start archivebox.service
systemctl enable archivebox.service
for I in $(seq 90); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/admin/login/ | grep -qE "200" && break
	[ $I -eq 90 ] && echo "archivebox: no answer on ${PORT}"
	sleep 1
done
echo "{\"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/archivebox.json
chown admin:admin /disk/admin/modules/_config_/archivebox.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
