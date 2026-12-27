#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset seafile##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/seafile
M=/usr/local/modules/seafile
PORT=8400
SERVICES="seafile seahub"

systemctl stop $SERVICES
MYSQL="mysql --defaults-file=/disk/admin/modules/mysql/conf.txt"
for DB in seafile_ccnet seafile_seafile seafile_seahub; do
	printf "DROP DATABASE IF EXISTS %s;\nCREATE DATABASE %s CHARACTER SET utf8mb4;\n" $DB $DB
done | $MYSQL
$MYSQL << EOF2
DROP USER IF EXISTS 'seafileUser'@'localhost';
CREATE USER 'seafileUser'@'localhost' IDENTIFIED BY '${DBPASS}';
GRANT ALL PRIVILEGES ON \`seafile\_%\`.* TO 'seafileUser'@'localhost';
FLUSH PRIVILEGES;
EOF2
$MYSQL seafile_seahub < $M/seahub/sql/mysql.sql

rm -rf $D
mkdir -p $D/conf $D/ccnet $D/seafile-data $D/run $D/logs
cp -a $M/seahub/media/avatars $D/avatars
cat > $D/conf/seafile.conf << EOF2
[fileserver]
host = 127.0.0.1
port = 8401

[database]
type = mysql
host = 127.0.0.1
port = 3306
user = seafileUser
password = ${DBPASS}
db_name = seafile_seafile
connection_charset = utf8
create_tables = true
EOF2
cat > $D/conf/seahub_settings.py << EOF2
SECRET_KEY = "$(pwgen -s 50 1)"
TIME_ZONE = "$(timedatectl show -P Timezone)"
CSRF_TRUSTED_ORIGINS = ["https://seafile.${PRIMARY}"]
EMAIL_USE_TLS = False
EMAIL_HOST = "127.0.0.1"
EMAIL_PORT = 25
DEFAULT_FROM_EMAIL = "seafile@${PRIMARY}"
SERVER_EMAIL = DEFAULT_FROM_EMAIL
EOF2
cat > $D/env << EOF2
HOME=$D
PYTHONPATH=$M/lib/python3.13/site-packages:$M/seahub:$M/seahub/thirdpart
PYTHONDONTWRITEBYTECODE=1
DJANGO_SETTINGS_MODULE=seahub.settings
CCNET_CONF_DIR=$D/ccnet
SEAFILE_CONF_DIR=$D/seafile-data
SEAFILE_DATA_DIR=$D/seafile-data
SEAFILE_CENTRAL_CONF_DIR=$D/conf
SEAFILE_RPC_PIPE_PATH=$D/run
SEAHUB_LOG_DIR=$D/logs
SEAFILE_LOG_TO_STDOUT=true
SEAFILE_SERVER_PROTOCOL=https
SEAFILE_SERVER_HOSTNAME=seafile.${PRIMARY}
SITE_ROOT=/
JWT_PRIVATE_KEY=$(pwgen -s 40 1)
SEAFILE_MYSQL_DB_HOST=127.0.0.1
SEAFILE_MYSQL_DB_PORT=3306
SEAFILE_MYSQL_DB_USER=seafileUser
SEAFILE_MYSQL_DB_PASSWORD=${DBPASS}
SEAFILE_MYSQL_DB_CCNET_DB_NAME=seafile_ccnet
SEAFILE_MYSQL_DB_SEAFILE_DB_NAME=seafile_seafile
SEAFILE_MYSQL_DB_SEAHUB_DB_NAME=seafile_seahub
CACHE_PROVIDER=redis
REDIS_HOST=127.0.0.1
REDIS_PORT=6379
EOF2
chown -R admin:admin $D
chmod 600 $D/env $D/conf/*
systemctl reset-failed $SERVICES 2> /dev/null
systemctl start $SERVICES
systemctl enable $SERVICES
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" -H "Host: seafile.${PRIMARY}" http://127.0.0.1:${PORT}/accounts/login/ | grep -q "200" && break
	[ $I -eq 120 ] && echo "seafile: no answer on ${PORT}"
	sleep 1
done
# The first administrator, by the rpc of the server
(set -a; . $D/env; ADMINEMAIL="$EMAIL" ADMINPASS="$PASSWD" runuser -u admin -- $M/venv/bin/python -c 'import os
from seaserv import ccnet_api
if ccnet_api.add_emailuser(os.environ["ADMINEMAIL"], os.environ["ADMINPASS"], 1, 1) < 0:
	raise SystemExit("seafile: admin not created")')
echo "{\"username\":\"${EMAIL}\", \"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"seafile_seafile\", \"dbuser\":\"seafileUser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/seafile.json
chown admin:admin /disk/admin/modules/_config_/seafile.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
