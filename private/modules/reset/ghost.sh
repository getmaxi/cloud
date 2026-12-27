#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset ghost##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/ghost
M=/usr/local/modules/ghost
PORT=8330

systemctl stop ghost.service
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt << EOF2
DROP DATABASE IF EXISTS ghostDB;
CREATE DATABASE ghostDB CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
DROP USER IF EXISTS 'ghostUser'@'localhost';
CREATE USER 'ghostUser'@'localhost' IDENTIFIED BY '${DBPASS}';
GRANT ALL PRIVILEGES ON ghostDB.* TO 'ghostUser'@'localhost';
FLUSH PRIVILEGES;
EOF2
rm -rf $D
mkdir -p $D
cp -a $M/content.bak $D/content
mkdir -p $D/content/data $D/content/images $D/content/media $D/content/files $D/content/logs $D/content/settings
cat > $D/config.production.json << EOF2
{
	"url": "https://ghost.${PRIMARY}",
	"server": { "host": "127.0.0.1", "port": ${PORT} },
	"database": { "client": "mysql", "connection": { "host": "127.0.0.1", "port": 3306, "user": "ghostUser", "password": "${DBPASS}", "database": "ghostDB" } },
	"mail": { "transport": "SMTP", "from": "ghost@${PRIMARY}", "options": { "host": "127.0.0.1", "port": 25, "secure": false, "ignoreTLS": true } },
	"paths": { "contentPath": "$D/content" },
	"logging": { "level": "error", "transports": ["stdout"] },
	"security": { "staffDeviceVerification": false },
	"privacy": { "useUpdateCheck": false, "useGravatar": false }
}
EOF2
chmod 600 $D/config.production.json
chown -R admin:admin $D
systemctl reset-failed ghost.service 2> /dev/null
systemctl start ghost.service
systemctl enable ghost.service
for I in $(seq 90); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/ghost/api/admin/site/ | grep -qE "200|301" && break
	[ $I -eq 90 ] && echo "ghost: no answer on ${PORT}"
	sleep 1
done
# The setup wizard: the owner and the title
jq -n --arg n "${CLOUDNAME}" --arg e "${EMAIL}" --arg p "${PASSWD}" '{setup:[{name:$n, email:$e, password:$p, blogTitle:$n}]}' | \
	curl -s -o $D/setup.log -w '%{http_code}' -H "Content-Type: application/json" -H "X-Forwarded-Proto: https" -H "Host: ghost.${PRIMARY}" -d @- http://127.0.0.1:${PORT}/ghost/api/admin/authentication/setup/ | grep -q 201 || echo "ghost: admin account failed, see $D/setup.log"
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"ghostDB\", \"dbuser\":\"ghostUser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/ghost.json
chown admin:admin /disk/admin/modules/_config_/ghost.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
