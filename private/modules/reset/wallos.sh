#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset wallos##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
AITOKEN="wallos.$(pwgen -s 32 1)"
D=/disk/admin/modules/wallos
M=/usr/local/modules/wallos

LOG=/tmp/reset-wallos-${DATE}.log
systemctl stop walloscron.timer
rm -rf $D
mkdir -p $D
cp -a $M/db.bak $D/db
[ -d $M/images/uploads.bak ] && cp -a $M/images/uploads.bak $D/uploads
mkdir -p $D/uploads/logos/avatars
chown -R www-data:www-data $D
cd $M
sudo -u www-data php endpoints/cronjobs/createdatabase.php > ${LOG} 2>&1
sudo -u www-data php endpoints/db/migrate.php >> ${LOG} 2>&1
# The first account is the admin, then the page of registration closes: posted here from the command line
printf '%s\n' "${CLOUDNAME}" "${EMAIL}" "${PASSWD}" | sudo -u www-data php -r '
$_SERVER["REQUEST_METHOD"] = "POST";
$_SERVER["HTTP_HOST"] = "localhost";
$_SERVER["REMOTE_ADDR"] = "127.0.0.1";
$_POST["username"] = trim(fgets(STDIN));
$_POST["email"] = trim(fgets(STDIN));
$_POST["password"] = $_POST["confirm_password"] = trim(fgets(STDIN));
$_POST["main_currency"] = "USD";
$_POST["language"] = "en";
require "registration.php";
' >> ${LOG} 2>&1
[ "$(sqlite3 $D/db/wallos.db "SELECT COUNT(*) FROM user" 2> /dev/null)" = "1" ] || echo "wallos: admin account failed, see ${LOG}"
# aiRouting is on this machine: its address is refused unless listed
sqlite3 $D/db/wallos.db << EOF2 || echo "wallos: AI provider failed"
UPDATE admin SET local_webhook_notifications_allowlist = '127.0.0.1:8093';
INSERT INTO ai_settings (user_id, type, api_key, model, url, enabled, run_schedule, selected) SELECT id, 'openai-compatible', '${AITOKEN}', '_chat_', 'http://127.0.0.1:8093/v1', 1, 'manual', 1 FROM user;
EOF2
systemctl enable --now walloscron.timer
echo "{\"email\":\"${EMAIL}\", \"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/wallos.json
chown admin:admin /disk/admin/modules/_config_/wallos.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
