#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset fossbilling##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
# A digit, a lower case and an upper case letter for FOSSBilling
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/fossbilling
M=/usr/local/modules/fossbilling
PORT=8256

systemctl stop fossbillingcron.timer
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt << EOF2
DROP DATABASE IF EXISTS fossbillingDB;
CREATE DATABASE fossbillingDB CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
DROP USER IF EXISTS 'fossbillingUser'@'localhost';
CREATE USER 'fossbillingUser'@'localhost' IDENTIFIED BY '${DBPASS}';
GRANT ALL PRIVILEGES ON fossbillingDB.* TO 'fossbillingUser'@'localhost';
FLUSH PRIVILEGES;
EOF2

rm -rf $D
mkdir -p $D
cp -a $M/data.bak $D/data
cp -a $M/install.bak $D/install
chown -R www-data:www-data $D

# The installer of the release, served on localhost only for the time of the installation: it writes config.php (through the
# link), the tables, the admin and the email templates. No GET of the installer first: its page writes a test into config.php
cd $M
sudo -u www-data php -S 127.0.0.1:${PORT} -t $M > /tmp/reset-fossbilling-server-${DATE}.log 2>&1 &
SERVER=$!
for I in $(seq 30); do
	curl -s -o /dev/null http://127.0.0.1:${PORT}/robots.txt && break
	sleep 1
done
curl -s -o /tmp/reset-fossbilling-${DATE}.html -w "%{http_code}\n" "http://127.0.0.1:${PORT}/install/install.php?a=install" \
	--data-urlencode "agreement=1" --data-urlencode "system_url=https://fossbilling.${PRIMARY}/" \
	--data-urlencode "database_hostname=localhost" --data-urlencode "database_port=3306" \
	--data-urlencode "database_name=fossbillingDB" --data-urlencode "database_username=fossbillingUser" \
	--data-urlencode "database_password=${DBPASS}" --data-urlencode "admin_name=Admin" --data-urlencode "admin_email=${EMAIL}" \
	--data-urlencode "admin_password=${PASSWD}" --data-urlencode "currency_code=USD" > /tmp/reset-fossbilling-${DATE}.log
kill $SERVER
wait $SERVER 2> /dev/null
rm -rf $D/install
grep -q "^200$" /tmp/reset-fossbilling-${DATE}.log && [ -s $D/config.php ] || echo "fossbilling: install failed, see /tmp/reset-fossbilling-${DATE}.html"
chmod 640 $D/config.php
# The company of the cloud instead of the demo values (the address and phone stay to fill in)
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt fossbillingDB << EOF2
UPDATE setting SET value = '${CLOUDNAME}' WHERE param = 'company_name';
UPDATE setting SET value = '${EMAIL}' WHERE param = 'company_email';
EOF2
systemctl enable --now fossbillingcron.timer

echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"fossbillingDB\", \"dbuser\":\"fossbillingUser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/fossbilling.json
chown admin:admin /disk/admin/modules/_config_/fossbilling.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
