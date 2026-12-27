#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset romm##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/romm
M=/usr/local/modules/romm
PORT=8411
SERVICES="romm rommworker"

systemctl stop $SERVICES
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS rommdb;
DROP USER IF EXISTS rommuser;
CREATE USER rommuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE rommdb OWNER rommuser;
\q
EOF2
redis-cli -n 43 FLUSHDB > /dev/null
rm -rf $D
mkdir -p $D/library/roms $D/library/bios $D/resources $D/assets $D/config $D/sync $D/tmp
touch $D/config/config.yml
cat > $D/env << EOF2
HOME=$D
PATH=$M/.venv/bin:/usr/local/bin:/usr/bin:/bin
PYTHONPATH=$M/backend
PYTHONUNBUFFERED=1
PYTHONDONTWRITEBYTECODE=1
OTEL_SDK_DISABLED=true
ROMM_BASE_PATH=$D
ROMM_TMP_PATH=$D/tmp
ROMM_BASE_URL=https://romm.${PRIMARY}
ROMM_AUTH_SECRET_KEY=$(openssl rand -hex 32)
ROMM_DB_DRIVER=postgresql
DB_HOST=127.0.0.1
DB_PORT=5432
DB_NAME=rommdb
DB_USER=rommuser
DB_PASSWD=${DBPASS}
REDIS_HOST=127.0.0.1
REDIS_PORT=6379
REDIS_DB=43
RQ_REDIS_URL=redis://127.0.0.1:6379/43
SMTP_HOST=127.0.0.1
SMTP_PORT=25
SMTP_FROM=romm@${PRIMARY}
SMTP_SECURITY=none
SCAN_WORKERS=2
EOF2
chmod 600 $D/env
chown -R admin:admin $D
su admin -c "cd $M/backend && set -a && . $D/env && $M/.venv/bin/alembic upgrade head && $M/.venv/bin/python startup.py" > $D/install.log 2>&1 || echo "romm: install failed, see $D/install.log"
systemctl reset-failed $SERVICES 2> /dev/null
systemctl start $SERVICES
systemctl enable $SERVICES
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/api/heartbeat | grep -q "200" && break
	[ $I -eq 120 ] && echo "romm: no answer on ${PORT}"
	sleep 1
done
# The first account is the admin and ends the setup wizard. The api wants the CSRF cookie back in a header
curl -s -o /dev/null -c $D/jar http://127.0.0.1:${PORT}/api/heartbeat
CSRF=$(awk '$6 == "romm_csrftoken" {print $7}' $D/jar)
jq -n --arg u "${CLOUDNAME}" --arg e "${EMAIL}" --arg p "${PASSWD}" '{username:$u, email:$e, password:$p, role:"admin"}' | \
	curl -s -o $D/signup.log -w "%{http_code}" -b $D/jar -H "x-csrftoken: ${CSRF}" -H "Content-Type: application/json" -d @- http://127.0.0.1:${PORT}/api/users | grep -q "201" && rm -f $D/signup.log || echo "romm: admin account failed: $(head -c 300 $D/signup.log)"
rm -f $D/jar
# Automatic login of the admin: /_rmlogin.php (homepage, Apache config of the json) signs in when mod_app has set Remote-User (the
# admin only) and gives the session cookie to the browser
cat > $D/rmlogin.php << 'PHPEOF'
<?php
header("Cache-Control: no-store");
$config = json_decode(@file_get_contents("/disk/admin/modules/_config_/romm.json"), true);
if (empty($_SERVER["HTTP_REMOTE_USER"]) || empty($config["password"])) {
	header("Location: /");
	exit;
}
// First call: the CSRF cookie, second: the login by basic authentication as the web app does
$cookies = [];
foreach (["heartbeat", "login"] as $page) {
	$pairs = implode("; ", array_map(fn($k) => $k . "=" . $cookies[$k][0], array_keys($cookies)));
	$ch = curl_init("http://127.0.0.1:8411/api/" . $page);
	curl_setopt_array($ch, [CURLOPT_RETURNTRANSFER => true, CURLOPT_HEADER => true, CURLOPT_TIMEOUT => 20]);
	if ($page == "login")
		curl_setopt_array($ch, [
			CURLOPT_POSTFIELDS => "{}",
			CURLOPT_USERPWD => $config["username"] . ":" . $config["password"],
			CURLOPT_HTTPHEADER => ["Content-Type: application/json", "Cookie: " . $pairs, "x-csrftoken: " . ($cookies["romm_csrftoken"][0] ?? "")],
		]);
	$response = curl_exec($ch);
	if (curl_getinfo($ch, CURLINFO_RESPONSE_CODE) == 0) {
		// Hibernated: the starting page wakes it and reloads this page
		$_GET["m"] = "romm";
		$_SERVER["REDIRECT_STATUS"] = "503";
		include "/usr/local/modules/apache2/pages/error.php";
		exit;
	}
	foreach (explode("\r\n", substr($response, 0, curl_getinfo($ch, CURLINFO_HEADER_SIZE))) as $line)
		if (preg_match("/^Set-Cookie:\s*([^=]+)=([^;]*)/i", $line, $match))
			$cookies[$match[1]] = [$match[2], $line];
}
foreach ($cookies as $cookie)
	header($cookie[1], false);
header("Location: /");
PHPEOF
chown root:root $D/rmlogin.php
chmod 644 $D/rmlogin.php
echo "{\"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\", \"dbname\":\"rommdb\", \"dbuser\":\"rommuser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/romm.json
chown admin:admin /disk/admin/modules/_config_/romm.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
