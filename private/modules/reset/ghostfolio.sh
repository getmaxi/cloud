#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset ghostfolio##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/ghostfolio
M=/usr/local/modules/ghostfolio
PORT=8332

systemctl stop ghostfolio.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS ghostfoliodb;
DROP USER IF EXISTS ghostfoliouser;
CREATE USER ghostfoliouser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE ghostfoliodb OWNER ghostfoliouser;
\q
EOF2
rm -rf $D
mkdir -p $D
cat > $D/env << EOF2
NODE_ENV=production
HOST=127.0.0.1
PORT=${PORT}
ROOT_URL=https://ghostfolio.${PRIMARY}
REDIS_HOST=127.0.0.1
REDIS_PORT=6379
REDIS_DB=22
ACCESS_TOKEN_SALT=$(pwgen -s 40 1)
JWT_SECRET_KEY=$(pwgen -s 40 1)
DATABASE_URL="postgresql://ghostfoliouser:${DBPASS}@127.0.0.1:5432/ghostfoliodb?connect_timeout=300"
EOF2
chmod 600 $D/env
chown -R admin:admin $D
redis-cli -n 22 flushdb > /dev/null
su admin -c "cd $M/apps/api && set -a && . $D/env && npx prisma migrate deploy && npx prisma db seed" > $D/install.log 2>&1 || echo "ghostfolio: migration failed, see $D/install.log"
systemctl reset-failed ghostfolio.service 2> /dev/null
systemctl start ghostfolio.service
systemctl enable ghostfolio.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/api/v1/health | grep -qE "200" && break
	[ $I -eq 60 ] && echo "ghostfolio: no answer on ${PORT}"
	sleep 1
done
# The first user is the admin: no password, a security token
PASSWD=$(curl -s -X POST -H "Content-Type: application/json" -d '{}' http://127.0.0.1:${PORT}/api/v1/user | tee $D/signup.log | jq -r '.accessToken // empty')
[ -n "${PASSWD}" ] || echo "ghostfolio: admin account failed, see $D/signup.log"
su postgres -c "psql -q ghostfoliodb" << EOF2
INSERT INTO "Property" (key, value) VALUES ('IS_USER_SIGNUP_ENABLED', 'false') ON CONFLICT (key) DO UPDATE SET value = 'false';
EOF2
# Automatic login of the admin: the web page wants the token typed in a dialog. /_gflogin.php (homepage, Apache config of the
# json) exchanges it for a session when mod_app has set Remote-User (the admin only) and stores it as the web app does
cat > $D/gflogin.php << 'PHPEOF'
<?php
header("Cache-Control: no-store");
$config = json_decode(@file_get_contents("/disk/admin/modules/_config_/ghostfolio.json"), true);
if (empty($_SERVER["HTTP_REMOTE_USER"]) || empty($config["password"])) {
	header("Location: /");
	exit;
}
$ch = curl_init("http://127.0.0.1:8332/api/v1/auth/anonymous");
curl_setopt_array($ch, [
	CURLOPT_RETURNTRANSFER => true,
	CURLOPT_HTTPHEADER => ["Content-Type: application/json"],
	CURLOPT_POSTFIELDS => json_encode(["accessToken" => $config["password"]]),
	CURLOPT_TIMEOUT => 20,
]);
$answer = json_decode(curl_exec($ch), true);
if (curl_getinfo($ch, CURLINFO_RESPONSE_CODE) == 0) {
	// Hibernated: the starting page wakes it and reloads this page
	$_GET["m"] = "ghostfolio";
	$_SERVER["REDIRECT_STATUS"] = "503";
	include "/usr/local/modules/apache2/pages/error.php";
	exit;
}
if (empty($answer["authToken"])) {
	header("Location: /");
	exit;
}
?>
<script>
localStorage.setItem("staySignedIn", "true");
localStorage.setItem("auth-token", <?= json_encode($answer["authToken"], JSON_HEX_TAG) ?>);
sessionStorage.setItem("auth-token", <?= json_encode($answer["authToken"], JSON_HEX_TAG) ?>);
location.replace("/en/home");
</script>
PHPEOF
chown root:root $D/gflogin.php
chmod 644 $D/gflogin.php
echo "{\"password\":\"${PASSWD}\", \"dbname\":\"ghostfoliodb\", \"dbuser\":\"ghostfoliouser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/ghostfolio.json
chown admin:admin /disk/admin/modules/_config_/ghostfolio.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
