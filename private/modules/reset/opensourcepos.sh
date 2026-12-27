#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset opensourcepos##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/opensourcepos
M=/usr/local/modules/opensourcepos

LOG=/tmp/reset-opensourcepos-${DATE}.log
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt << EOF2
DROP DATABASE IF EXISTS opensourceposDB;
CREATE DATABASE opensourceposDB CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
DROP USER IF EXISTS 'opensourceposUser'@'localhost';
CREATE USER 'opensourceposUser'@'localhost' IDENTIFIED BY '${DBPASS}';
GRANT ALL PRIVILEGES ON opensourceposDB.* TO 'opensourceposUser'@'localhost';
FLUSH PRIVILEGES;
EOF2
rm -rf $D
mkdir -p $D
cp -a $M/writable.bak $D/writable
cp -a $M/public/uploads.bak $D/uploads 2> /dev/null || mkdir -p $D/uploads
cat > $D/env << EOF2
CI_ENVIRONMENT=production
app.allowedHostnames='opensourcepos.${PRIMARY}'
database.default.hostname='127.0.0.1'
database.default.database='opensourceposDB'
database.default.username='opensourceposUser'
database.default.password='${DBPASS}'
database.default.DBDriver='MySQLi'
database.default.DBPrefix='ospos_'
encryption.key='$(openssl rand -hex 32)'
throttle.key='$(pwgen -s 32 1)'
logger.threshold=0
app.db_log_enabled=false
honeypot.hidden=true
honeypot.label='Fill This Field'
honeypot.name='honeypot'
honeypot.template='<label>{label}</label><input type="text" name="{name}" value="">'
honeypot.container='<div style="display:none">{template}</div>'
DISALLOW_PASSWORD_CHANGE=false
EOF2
chmod 640 $D/env
chown -R www-data:www-data $D
cd $M
# The migrations create the employee admin, password pointofsale
sudo -u www-data php spark migrate -n App > ${LOG} 2>&1
HASH=$(printf "%s" "${PASSWD}" | php -r 'echo password_hash(stream_get_contents(STDIN), PASSWORD_DEFAULT);')
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt opensourceposDB >> ${LOG} 2>&1 << EOF2 || echo "opensourcepos: install failed, see ${LOG}"
UPDATE ospos_employees SET username = '${CLOUDNAME}', password = '${HASH}', hash_version = 2 WHERE username = 'admin';
UPDATE ospos_people SET first_name = '${CLOUDNAME}', last_name = '', email = 'admin@${PRIMARY}' WHERE first_name = 'John' AND last_name = 'Doe';
UPDATE ospos_app_config SET value = '${CLOUDNAME}' WHERE \`key\` = 'company';
EOF2
echo "{\"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\", \"dbname\":\"opensourceposDB\", \"dbuser\":\"opensourceposUser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/opensourcepos.json
chown admin:admin /disk/admin/modules/_config_/opensourcepos.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
