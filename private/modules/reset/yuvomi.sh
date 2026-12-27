#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset yuvomi##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/yuvomi
M=/usr/local/modules/yuvomi
PORT=8340

systemctl stop yuvomi.service
rm -rf $D
mkdir -p $D/data $D/backups $D/modules
cat > $D/env << EOF2
NODE_ENV=production
BIND_ADDRESS=127.0.0.1
PORT=${PORT}
LOG_LEVEL=warn
DATA_DIR=$D/data
DB_PATH=$D/data/yuvomi.db
BACKUP_DIR=$D/backups
MODULES_DIR=$D/modules
SESSION_SECRET=$(pwgen -s 48 1)
SESSION_SECURE=false
TRUST_PROXY=1
DB_ENCRYPTION_KEY=$(pwgen -s 48 1)
WEATHER_UNITS=imperial
OPENWEATHER_UNITS=imperial
EOF2
chmod 600 $D/env
chown -R admin:admin $D
# As setup.js, that asks its questions on a terminal
cat > $D/admin.mjs << EOF2
const { hashPassword } = await import("$M/server/utils/password.js");
const db = await import("$M/server/db.js");
db.init?.();
db.get().prepare("INSERT INTO users (username, display_name, password_hash, avatar_color, role) VALUES (?, ?, ?, '#007AFF', 'admin')").run("${CLOUDNAME}", "${CLOUDNAME}", await hashPassword("${PASSWD}"));
process.exit(0);
EOF2
chown admin:admin $D/admin.mjs
su admin -c "cd $M && set -a && . $D/env && node $D/admin.mjs" > $D/install.log 2>&1 || echo "yuvomi: admin account failed, see $D/install.log"
rm -f $D/admin.mjs
systemctl reset-failed yuvomi.service 2> /dev/null
systemctl start yuvomi.service
systemctl enable yuvomi.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/ | grep -qE "200|302" && break
	[ $I -eq 60 ] && echo "yuvomi: no answer on ${PORT}"
	sleep 1
done
echo "{\"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/yuvomi.json
chown admin:admin /disk/admin/modules/_config_/yuvomi.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
