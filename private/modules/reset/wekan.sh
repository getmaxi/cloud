#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset wekan##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/wekan
PORT=8373

systemctl stop wekan.service
MONGOPASS=$(jq -r ".password" /disk/admin/modules/_config_/mongodb.json)
# The replica set of the mongodb module, once it is primary
systemctl start mongodb.service
for I in $(seq 30); do
	mongosh --quiet --host 127.0.0.1 -u admin --password="$MONGOPASS" --authenticationDatabase admin --eval "rs.status().myState" 2> /dev/null | grep -q "^1$" && break
	sleep 1
done
mongosh --quiet --host 127.0.0.1 -u admin --password="$MONGOPASS" --authenticationDatabase admin > /dev/null << EOF2
use wekandb
// dropDatabase needs dbAdminAnyDatabase (not a role of admin): the collections, one by one
db.getCollectionNames().forEach(function (c) { db.getCollection(c).drop() })
if (db.getUser("wekanuser")) db.dropUser("wekanuser")
db.createUser({ user: "wekanuser", pwd: "${DBPASS}", roles: [{ role: "readWrite", db: "wekandb" }, { role: "dbAdmin", db: "wekandb" }] })
EOF2
rm -rf $D
mkdir -p $D/files
cat > $D/env << EOF2
NODE_ENV=production
HOME=$D
BIND_IP=127.0.0.1
PORT=${PORT}
ROOT_URL=https://wekan.${PRIMARY}
MONGO_URL=mongodb://wekanuser:${DBPASS}@127.0.0.1:27017/wekandb?authSource=wekandb
WRITABLE_PATH=$D/files
WITH_API=true
MAIL_URL=smtp://127.0.0.1:25/?ignoreTLS=true
MAIL_FROM=wekan@${PRIMARY}
EOF2
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed wekan.service 2> /dev/null
systemctl start wekan.service
systemctl enable wekan.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/sign-in | grep -qE "200" && break
	[ $I -eq 120 ] && echo "wekan: no answer on ${PORT}"
	sleep 1
done
# The first account is the admin, then the registration is closed
jq -n --arg n "${CLOUDNAME}" --arg e "${EMAIL}" --arg p "${PASSWD}" '{username:$n, email:$e, password:$p}' | \
	curl -s -o $D/signup.log -H "Content-Type: application/json" -d @- http://127.0.0.1:${PORT}/users/register
grep -q '"token"' $D/signup.log || echo "wekan: admin account failed, see $D/signup.log"
mongosh --quiet --host 127.0.0.1 -u admin --password="$MONGOPASS" --authenticationDatabase admin > /dev/null << EOF2
use wekandb
db.settings.updateMany({}, { \$set: { disableRegistration: true } })
db.users.updateOne({ username: "${CLOUDNAME}" }, { \$set: { isAdmin: true } })
EOF2
# Automatic login of the admin: its login goes through a websocket. /_wklogin.php (homepage, Apache config of the json) asks for
# a session when mod_app has set Remote-User (the admin only) and stores it as Meteor does
cat > $D/wklogin.php << 'PHPEOF'
<?php
header("Cache-Control: no-store");
$config = json_decode(@file_get_contents("/disk/admin/modules/_config_/wekan.json"), true);
if (empty($_SERVER["HTTP_REMOTE_USER"]) || empty($config["password"])) {
	header("Location: /");
	exit;
}
$ch = curl_init("http://127.0.0.1:8373/users/login");
curl_setopt_array($ch, [
	CURLOPT_RETURNTRANSFER => true,
	CURLOPT_HTTPHEADER => ["Content-Type: application/json"],
	CURLOPT_POSTFIELDS => json_encode(["username" => $config["username"], "password" => $config["password"]]),
	CURLOPT_TIMEOUT => 20,
]);
$answer = json_decode(curl_exec($ch), true);
if (curl_getinfo($ch, CURLINFO_RESPONSE_CODE) == 0) {
	// Hibernated: the starting page wakes it and reloads this page
	$_GET["m"] = "wekan";
	$_SERVER["REDIRECT_STATUS"] = "503";
	include "/usr/local/modules/apache2/pages/error.php";
	exit;
}
if (empty($answer["token"])) {
	header("Location: /");
	exit;
}
?>
<script>
localStorage.setItem("Meteor.userId", <?= json_encode($answer["id"], JSON_HEX_TAG) ?>);
localStorage.setItem("Meteor.loginToken", <?= json_encode($answer["token"], JSON_HEX_TAG) ?>);
localStorage.setItem("Meteor.loginTokenExpires", new Date(<?= json_encode($answer["tokenExpires"], JSON_HEX_TAG) ?>).toString());
location.replace("/");
</script>
PHPEOF
chown root:root $D/wklogin.php
chmod 644 $D/wklogin.php
echo "{\"email\":\"${EMAIL}\", \"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/wekan.json
chown admin:admin /disk/admin/modules/_config_/wekan.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
