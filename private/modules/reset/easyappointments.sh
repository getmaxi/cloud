#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset easyappointments##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/easyappointments
M=/usr/local/modules/easyappointments

LOG=/tmp/reset-easyappointments-${DATE}.log
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt << EOF2
DROP DATABASE IF EXISTS easyappointmentsDB;
CREATE DATABASE easyappointmentsDB CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
DROP USER IF EXISTS 'easyappointmentsUser'@'localhost';
CREATE USER 'easyappointmentsUser'@'localhost' IDENTIFIED BY '${DBPASS}';
GRANT ALL PRIVILEGES ON easyappointmentsDB.* TO 'easyappointmentsUser'@'localhost';
FLUSH PRIVILEGES;
EOF2
rm -rf $D
mkdir -p $D
cp -a $M/storage.bak $D/storage
cat > $D/config.php << EOF2
<?php
class Config {
	const BASE_URL = 'https://easyappointments.${PRIMARY}';
	const LANGUAGE = 'english';
	const DEBUG_MODE = false;
	const DB_HOST = '127.0.0.1';
	const DB_NAME = 'easyappointmentsDB';
	const DB_USERNAME = 'easyappointmentsUser';
	const DB_PASSWORD = '${DBPASS}';
}
EOF2
chown -R www-data:www-data $D
chmod 640 $D/config.php
cd $M
# The console creates the tables and the user administrator, renamed here with our password
sudo -u www-data php index.php console install > ${LOG} 2>&1
HASH=$(printf "%s" "${PASSWD}" | php -r 'echo password_hash(stream_get_contents(STDIN), PASSWORD_BCRYPT, ["cost" => 12]);')
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt easyappointmentsDB >> ${LOG} 2>&1 << EOF2 || echo "easyappointments: install failed, see ${LOG}"
UPDATE ea_users JOIN ea_user_settings ON ea_user_settings.id_users = ea_users.id SET ea_users.first_name = '${CLOUDNAME}', ea_users.last_name = 'Admin', ea_users.email = '${EMAIL}', ea_user_settings.username = '${CLOUDNAME}', ea_user_settings.password = '${HASH}' WHERE ea_user_settings.username = 'administrator';
UPDATE ea_settings SET value = '${CLOUDNAME}' WHERE name = 'company_name';
UPDATE ea_settings SET value = '${EMAIL}' WHERE name = 'company_email';
EOF2
echo "{\"email\":\"${EMAIL}\", \"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\", \"dbname\":\"easyappointmentsDB\", \"dbuser\":\"easyappointmentsUser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/easyappointments.json
chown admin:admin /disk/admin/modules/_config_/easyappointments.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
