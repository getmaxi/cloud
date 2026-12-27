#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset glpi##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/glpi
M=/usr/local/modules/glpi

LOG=/tmp/reset-glpi-${DATE}.log
systemctl stop glpicron.timer
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt << EOF2
DROP DATABASE IF EXISTS glpiDB;
CREATE DATABASE glpiDB CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
DROP USER IF EXISTS 'glpiUser'@'localhost';
CREATE USER 'glpiUser'@'localhost' IDENTIFIED BY '${DBPASS}';
GRANT ALL PRIVILEGES ON glpiDB.* TO 'glpiUser'@'localhost';
FLUSH PRIVILEGES;
EOF2
rm -rf $D
mkdir -p $D
cp -a $M/config.bak $D/config
cp -a $M/files.bak $D/files
chown -R www-data:www-data $D
cd $M
sudo -u www-data php bin/console db:install --db-host=127.0.0.1 --db-name=glpiDB --db-user=glpiUser --db-password="${DBPASS}" --default-language=en_US --no-telemetry --force --no-interaction > ${LOG} 2>&1 || echo "glpi: install failed, see ${LOG}"
# Only one of the accounts made by the installation stays, with our name and password
HASH=$(printf "%s" "${PASSWD}" | php -r 'echo password_hash(stream_get_contents(STDIN), PASSWORD_DEFAULT);')
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt glpiDB >> ${LOG} 2>&1 << EOF2 || echo "glpi: admin account failed, see ${LOG}"
UPDATE glpi_users SET name = '${CLOUDNAME}', password = '${HASH}' WHERE name = 'glpi';
UPDATE glpi_users SET is_active = 0, password = '' WHERE name IN ('post-only', 'tech', 'normal');
UPDATE glpi_configs SET value = 'https://glpi.${PRIMARY}' WHERE name = 'url_base';
UPDATE glpi_configs SET value = '${EMAIL}' WHERE name = 'admin_email';
UPDATE glpi_configs SET value = '0' WHERE name = 'is_demo_dashboards';
EOF2
systemctl enable --now glpicron.timer
echo "{\"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\", \"dbname\":\"glpiDB\", \"dbuser\":\"glpiUser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/glpi.json
chown admin:admin /disk/admin/modules/_config_/glpi.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
