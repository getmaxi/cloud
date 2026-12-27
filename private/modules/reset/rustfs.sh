#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset rustfs##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/rustfs
PORT=8303

systemctl stop rustfs.service
rm -rf $D
mkdir -p $D/data $D/logs
cat > $D/env << EOF2
RUSTFS_ACCESS_KEY=${CLOUDNAME}
RUSTFS_SECRET_KEY=${PASSWD}
RUSTFS_VOLUMES=$D/data
RUSTFS_ADDRESS=127.0.0.1:${PORT}
RUSTFS_CONSOLE_ENABLE=true
RUSTFS_CONSOLE_ADDRESS=127.0.0.1:8304
RUSTFS_OBS_LOG_DIRECTORY=$D/logs
RUSTFS_OBS_LOGGER_LEVEL=warn
EOF2
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed rustfs.service 2> /dev/null
systemctl start rustfs.service
systemctl enable rustfs.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/health | grep -qE "200" && break
	[ $I -eq 120 ] && echo "rustfs: no answer on ${PORT}"
	sleep 1
done
echo "{\"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/rustfs.json
chown admin:admin /disk/admin/modules/_config_/rustfs.json

# Automatic login of the admin: the console signs its requests in the browser (no password in a form for mod_app to swap).
# /_rflogin.php (the homepage, Apache config of the json) asks for credentials of 12 hours when mod_app has set Remote-User
# (the admin only) and leaves them where the console keeps its session. The main key isn't sent to the browser
cat > $D/rflogin.php << 'PHPEOF'
<?php
header("Cache-Control: no-store");
$config = json_decode(@file_get_contents("/disk/admin/modules/_config_/rustfs.json"), true);
if (empty($_SERVER["HTTP_REMOTE_USER"]) || empty($config["username"]) || empty($config["password"])) {
	header("Location: /rustfs/console/");
	exit;
}
// This page isn't proxied: a hibernated RustFS is woken by the starting page, which reloads this page until it is ready
$ch = curl_init("http://127.0.0.1:8303/health");
curl_setopt_array($ch, [CURLOPT_RETURNTRANSFER => true, CURLOPT_TIMEOUT => 3]);
curl_exec($ch);
if (curl_getinfo($ch, CURLINFO_RESPONSE_CODE) != 200) {
	$_GET["m"] = "rustfs";
	$_SERVER["REDIRECT_STATUS"] = "503";
	include "/usr/local/modules/apache2/pages/error.php";
	exit;
}
$ch = curl_init("http://127.0.0.1:8303/");
curl_setopt_array($ch, [
	CURLOPT_RETURNTRANSFER => true,
	CURLOPT_POSTFIELDS => "Action=AssumeRole&Version=2011-06-15&DurationSeconds=43200",
	CURLOPT_USERPWD => $config["username"] . ":" . $config["password"],
	CURLOPT_AWS_SIGV4 => "aws:amz:us-east-1:sts",
	CURLOPT_TIMEOUT => 20,
]);
$response = curl_exec($ch);
$session = [];
foreach (["AccessKeyId", "SecretAccessKey", "SessionToken", "Expiration"] as $key)
	if (preg_match("#<$key>([^<]+)</$key>#", $response, $match))
		$session[$key] = html_entity_decode($match[1]);
if (count($session) != 4) {
	header("Location: /rustfs/console/");
	exit;
}
$json = json_encode(json_encode($session), JSON_HEX_TAG | JSON_HEX_AMP);
echo "<!DOCTYPE html><script>localStorage.setItem(\"auth.credentials\", $json); location.replace(\"/rustfs/console/\");</script>";
PHPEOF
chown root:root $D/rflogin.php
chmod 644 $D/rflogin.php

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
