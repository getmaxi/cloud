#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset espocrm##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/espocrm
M=/usr/local/modules/espocrm

LOG=/tmp/reset-espocrm-${DATE}.log
systemctl stop espocrmcron.timer
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt << EOF2
DROP DATABASE IF EXISTS espocrmDB;
CREATE DATABASE espocrmDB CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
DROP USER IF EXISTS 'espocrmUser'@'localhost';
CREATE USER 'espocrmUser'@'localhost' IDENTIFIED BY '${DBPASS}';
GRANT ALL PRIVILEGES ON espocrmDB.* TO 'espocrmUser'@'localhost';
FLUSH PRIVILEGES;
EOF2
rm -rf $D
mkdir -p $D
cp -a $M/data.bak $D/data
cp -a $M/custom.bak $D/custom
cp -a $M/client/custom.bak $D/clientcustom
chown -R www-data:www-data $D
cd $M
# The installation wizard done here, step by step
step() {
	sudo -u www-data php install/cli.php -a "$1" -d "$2" >> ${LOG} 2>&1 || echo "espocrm: step $1 failed, see ${LOG}"
}
step step1 "user-lang=en_US"
step setupConfirmation "db-platform=Mysql&host-name=127.0.0.1&db-name=espocrmDB&db-user-name=espocrmUser&db-user-password=${DBPASS}"
step checkPermission "user-lang=en_US"
step saveSettings "site-url=https://espocrm.${PRIMARY}&default-permissions-user=www-data&default-permissions-group=www-data"
step buildDatabase "user-lang=en_US"
step createUser "user-name=admin&user-pass=${PASSWD}"
step finish "user-lang=en_US"
# The login sends base64(name:password) in a header, then base64(name:token) in the next requests: Apache2 puts our name and
# password for the placeholders of mod_app (X2Fw... is "_app_username_:"), then our name only. "admin:" is YWRtaW46
cat > $D/apache2.conf << EOF2
RequestHeader set Espo-Authorization "$(printf "admin:%s" "${PASSWD}" | base64 -w 0)" "expr=-n req('Remote-User') && req('Espo-Authorization') =~ /^X2FwcF91c2VybmFtZV86/ && req('Espo-Authorization-By-Token') != 'true'"
RequestHeader edit Espo-Authorization "^X2FwcF91c2VybmFtZV86" "YWRtaW46"
RequestHeader edit Authorization "^Basic X2FwcF91c2VybmFtZV86" "Basic YWRtaW46"
EOF2
chown root:root $D/apache2.conf
chmod 600 $D/apache2.conf
# The new secret, also when reset again
systemctl reload apache2.service
systemctl enable --now espocrmcron.timer
echo "{\"username\":\"admin\", \"password\":\"${PASSWD}\", \"dbname\":\"espocrmDB\", \"dbuser\":\"espocrmUser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/espocrm.json
chown admin:admin /disk/admin/modules/_config_/espocrm.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
