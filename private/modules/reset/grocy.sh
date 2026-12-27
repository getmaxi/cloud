#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset grocy##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/grocy
M=/usr/local/modules/grocy

rm -rf $D
mkdir -p $D
cp -a $M/data.bak $D/data
mkdir -p $D/data/viewcache $D/data/storage $D/data/plugins $D/data/backups
cp $M/config-dist.php $D/data/config.php
chown -R www-data:www-data $D
chmod 640 $D/data/config.php
# The first page creates the database with the user admin, password admin
sudo -u www-data php -S 127.0.0.1:8329 -t $M/public > /dev/null 2>&1 &
PID=$!
curl -s -L -o /dev/null --retry 20 --retry-delay 1 --retry-connrefused http://127.0.0.1:8329/
kill ${PID}
printf '%s\n%s\n' "${CLOUDNAME}" "${PASSWD}" | sudo -u www-data php -r '
$db = new PDO("sqlite:/disk/admin/modules/grocy/data/grocy.db");
$query = $db->prepare("UPDATE users SET username = ?, password = ? WHERE username = \"admin\"");
$query->execute([trim(fgets(STDIN)), password_hash(trim(fgets(STDIN)), PASSWORD_ARGON2ID)]);
exit($query->rowCount() == 1 ? 0 : 1);
' || echo "grocy: admin account failed"
echo "{\"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/grocy.json
chown admin:admin /disk/admin/modules/_config_/grocy.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
