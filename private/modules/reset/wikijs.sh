#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset wikijs##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/wikijs
PORT=8341

systemctl stop wikijs.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS wikijsdb;
DROP USER IF EXISTS wikijsuser;
CREATE USER wikijsuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE wikijsdb OWNER wikijsuser;
\q
EOF2
su postgres -c "psql -q -d wikijsdb" << EOF2
CREATE EXTENSION IF NOT EXISTS ltree;
CREATE EXTENSION IF NOT EXISTS pg_trgm;
EOF2
rm -rf $D
mkdir -p $D/data
cat > $D/config.yml << EOF2
port: ${PORT}
bindIP: 127.0.0.1
db:
  host: 127.0.0.1
  port: 5432
  user: wikijsuser
  pass: ${DBPASS}
  db: wikijsdb
  schema: public
  ssl: false
logLevel: warn
logFormat: default
offline: false
dataPath: $D/data
bodyParserLimit: 5242880
scheduler:
  workers: 1
EOF2
# The first start creates the admin with these two
cat > $D/env << EOF2
NODE_ENV=production
ADMIN_EMAIL=${EMAIL}
ADMIN_PASS=${PASSWD}
EOF2
chmod 600 $D/config.yml
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed wikijs.service 2> /dev/null
systemctl start wikijs.service
systemctl enable wikijs.service
for I in $(seq 90); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/login | grep -qE "200" && break
	[ $I -eq 90 ] && echo "wikijs: no answer on ${PORT}"
	sleep 1
done
echo "NODE_ENV=production" > $D/env
SITE=$(su postgres -c "psql -tA wikijsdb -c 'SELECT id FROM public.sites LIMIT 1'")
STRATEGY=$(su postgres -c "psql -tA wikijsdb -c \"SELECT id FROM public.authentication WHERE module = 'local' LIMIT 1\"")
# Automatic login of the admin: /_wjlogin.php (homepage, Apache config of the json) signs in when mod_app has set Remote-User (the
# admin only) and gives the session cookie to the browser
cat > $D/wjlogin.php << 'PHPEOF'
<?php
header("Cache-Control: no-store");
$config = json_decode(@file_get_contents("/disk/admin/modules/_config_/wikijs.json"), true);
if (empty($_SERVER["HTTP_REMOTE_USER"]) || empty($config["password"])) {
	header("Location: /");
	exit;
}
$ch = curl_init("http://127.0.0.1:8341/_api/sites/{$config["site"]}/auth/login");
curl_setopt_array($ch, [
	CURLOPT_RETURNTRANSFER => true,
	CURLOPT_HEADER => true,
	CURLOPT_CUSTOMREQUEST => "PUT",
	CURLOPT_HTTPHEADER => ["Host: " . $_SERVER["HTTP_HOST"], "Origin: https://" . $_SERVER["HTTP_HOST"], "X-Forwarded-Proto: https", "X-Forwarded-Host: " . $_SERVER["HTTP_HOST"], "Content-Type: application/json"],
	CURLOPT_POSTFIELDS => json_encode(["strategyId" => $config["strategy"], "username" => $config["email"], "password" => $config["password"]]),
	CURLOPT_TIMEOUT => 20,
]);
$response = curl_exec($ch);
if (curl_getinfo($ch, CURLINFO_RESPONSE_CODE) == 0) {
	// Hibernated: the starting page wakes it and reloads this page
	$_GET["m"] = "wikijs";
	$_SERVER["REDIRECT_STATUS"] = "503";
	include "/usr/local/modules/apache2/pages/error.php";
	exit;
}
foreach (explode("\r\n", substr($response, 0, curl_getinfo($ch, CURLINFO_HEADER_SIZE))) as $line)
	if (stripos($line, "Set-Cookie:") === 0)
		header($line, false);
header("Location: /");
PHPEOF
chown root:root $D/wjlogin.php
chmod 644 $D/wjlogin.php
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"site\":\"${SITE}\", \"strategy\":\"${STRATEGY}\", \"dbname\":\"wikijsdb\", \"dbuser\":\"wikijsuser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/wikijs.json
chown admin:admin /disk/admin/modules/_config_/wikijs.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
