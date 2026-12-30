#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset kimai##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/kimai
M=/usr/local/modules/kimai

LOG=/tmp/reset-kimai-${DATE}.log
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt << EOF2
DROP DATABASE IF EXISTS kimaiDB;
CREATE DATABASE kimaiDB CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
DROP USER IF EXISTS 'kimaiUser'@'localhost';
CREATE USER 'kimaiUser'@'localhost' IDENTIFIED BY '${DBPASS}';
GRANT ALL PRIVILEGES ON kimaiDB.* TO 'kimaiUser'@'localhost';
FLUSH PRIVILEGES;
EOF2
rm -rf $D
mkdir -p $D/var
[ -d $M/var.bak ] && cp -a $M/var.bak/. $D/var/
# Compiled at the installation, before var was a link: its relative paths to vendor/ are wrong here
rm -rf $D/var/cache/prod
DBVERSION=$(mysql --defaults-file=/disk/admin/modules/mysql/conf.txt -N -e "SELECT VERSION()" | cut -d- -f1)
cat > $D/env.local << EOF2
APP_ENV=prod
APP_SECRET=$(pwgen -s 48 1)
DATABASE_URL="mysql://kimaiUser:${DBPASS}@127.0.0.1:3306/kimaiDB?charset=utf8mb4&serverVersion=${DBVERSION}-MariaDB"
MAILER_FROM=kimai@${PRIMARY}
MAILER_URL=smtp://127.0.0.1:25?verify_peer=0
DEFAULT_URI=https://kimai.${PRIMARY}
TRUSTED_PROXIES=127.0.0.1
EOF2
chown -R www-data:www-data $D
chmod 640 $D/env.local
cd $M
sudo -u www-data php bin/console kimai:install --no-interaction > ${LOG} 2>&1 || echo "kimai: install failed, see ${LOG}"
sudo -u www-data php bin/console kimai:user:create "${CLOUDNAME}" "${EMAIL}" ROLE_SUPER_ADMIN "${PASSWD}" --no-interaction >> ${LOG} 2>&1 || echo "kimai: admin account failed, see ${LOG}"
# Its first screens, seen
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt kimaiDB -e "INSERT INTO kimai2_user_preferences (user_id, name, value) SELECT id, '__wizards__', 'intro,profile' FROM kimai2_users" >> ${LOG} 2>&1 || echo "kimai: wizard failed, see ${LOG}"
echo "{\"email\":\"${EMAIL}\", \"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\", \"dbname\":\"kimaiDB\", \"dbuser\":\"kimaiUser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/kimai.json
chown admin:admin /disk/admin/modules/_config_/kimai.json

exit 0
