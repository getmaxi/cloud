#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset apacheanswer##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/apacheanswer
M=/usr/local/modules/apacheanswer
PORT=8371

systemctl stop apacheanswer.service
rm -rf $D
mkdir -p $D/data
# Read by the installation only: SQLite and the admin account
cat > $D/env << EOF2
AUTO_INSTALL=true
INSTALL_PORT=${PORT}
DB_TYPE=sqlite3
DB_FILE=$D/data/answer.db
LANGUAGE=en-US
SITE_NAME=${CLOUDNAME}
SITE_URL=https://apacheanswer.${PRIMARY}
CONTACT_EMAIL=${EMAIL}
ADMIN_NAME=${CLOUDNAME}
ADMIN_PASSWORD=${PASSWD}
ADMIN_EMAIL=${EMAIL}
EXTERNAL_CONTENT_DISPLAY=ask_before_display
SITE_ADDR=127.0.0.1:${PORT}
EOF2
chmod 600 $D/env
chown -R admin:admin $D
# It waits for its web installer when a setting is refused
su admin -c "cd $D && set -a && . $D/env && timeout 120 $M/answer init -C $D/data" > $D/install.log 2>&1 || echo "apacheanswer: installation failed, see $D/install.log"
rm $D/env
systemctl reset-failed apacheanswer.service 2> /dev/null
systemctl start apacheanswer.service
systemctl enable apacheanswer.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/healthz | grep -qE "200" && break
	[ $I -eq 60 ] && echo "apacheanswer: no answer on ${PORT}"
	sleep 1
done
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/apacheanswer.json
chown admin:admin /disk/admin/modules/_config_/apacheanswer.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
