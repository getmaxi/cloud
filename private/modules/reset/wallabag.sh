#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset wallabag##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/wallabag
M=/usr/local/modules/wallabag

LOG=/tmp/reset-wallabag-${DATE}.log
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt << EOF2
DROP DATABASE IF EXISTS wallabagDB;
CREATE DATABASE wallabagDB CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
DROP USER IF EXISTS 'wallabagUser'@'localhost';
CREATE USER 'wallabagUser'@'localhost' IDENTIFIED BY '${DBPASS}';
GRANT ALL PRIVILEGES ON wallabagDB.* TO 'wallabagUser'@'localhost';
FLUSH PRIVILEGES;
EOF2
rm -rf $D
mkdir -p $D/var $D/data
[ -d $M/var.bak ] && cp -a $M/var.bak/. $D/var/
[ -d $M/data.bak ] && cp -a $M/data.bak/. $D/data/
sed -e "s|^\( *database_password:\).*|\1 '${DBPASS}'|" -e "s|^\( *database_name:\).*|\1 wallabagDB|" -e "s|^\( *database_user:\).*|\1 wallabagUser|" \
	-e "s|^\( *database_port:\).*|\1 3306|" -e "s|^\( *domain_name:\).*|\1 https://wallabag.${PRIMARY}|" -e "s|^\( *server_name:\).*|\1 \"wallabag of ${CLOUDNAME}\"|" \
	-e "s|^\( *mailer_dsn:\).*|\1 smtp://127.0.0.1:25?verify_peer=0|" -e "s|^\( *secret:\).*|\1 $(pwgen -s 40 1)|" -e "s|^\( *fosuser_registration:\).*|\1 false|" \
	-e "s|^\( *twofactor_sender:\).*|\1 wallabag@${PRIMARY}|" -e "s|^\( *from_email:\).*|\1 wallabag@${PRIMARY}|" $M/app/config/parameters.yml.bak > $D/parameters.yml
chown -R www-data:www-data $D
chmod 640 $D/parameters.yml
cd $M
# Not interactive, the installation makes the admin wallabag, password wallabag: ours instead
sudo -u www-data php bin/console wallabag:install --env=prod --no-interaction > ${LOG} 2>&1
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt wallabagDB >> ${LOG} 2>&1 << EOF2 || echo "wallabag: install failed, see ${LOG}"
UPDATE wallabag_user SET username = '${CLOUDNAME}', username_canonical = '${CLOUDNAME}', email = '${EMAIL}', email_canonical = '${EMAIL}' WHERE username = 'wallabag';
EOF2
sudo -u www-data php bin/console fos:user:change-password "${CLOUDNAME}" "${PASSWD}" --env=prod --no-interaction >> ${LOG} 2>&1 || echo "wallabag: admin account failed, see ${LOG}"
echo "{\"email\":\"${EMAIL}\", \"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\", \"dbname\":\"wallabagDB\", \"dbuser\":\"wallabagUser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/wallabag.json
chown admin:admin /disk/admin/modules/_config_/wallabag.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
