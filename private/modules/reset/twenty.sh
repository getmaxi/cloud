#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset twenty##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
AITOKEN="twenty.$(pwgen -s 32 1)"
D=/disk/admin/modules/twenty
M=/usr/local/modules/twenty
PORT=8374

systemctl stop twentyworker.service twenty.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS twentydb;
DROP USER IF EXISTS twentyuser;
CREATE USER twentyuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE twentydb OWNER twentyuser;
\q
EOF2
su postgres -c "psql -q -d twentydb" << EOF2
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "unaccent";
EOF2
redis-cli -n 33 flushdb > /dev/null
rm -rf $D
mkdir -p $D/storage
cat > $D/env << EOF2
NODE_ENV=production
HOME=$D
NODE_PORT=${PORT}
SERVER_URL=https://twenty.${PRIMARY}
FRONT_AUTO_BASE_URL=true
PG_DATABASE_URL=postgresql://twentyuser:${DBPASS}@127.0.0.1:5432/twentydb
REDIS_URL=redis://127.0.0.1:6379/33
APP_SECRET=$(openssl rand -hex 32)
ENCRYPTION_KEY=$(openssl rand -hex 32)
STORAGE_TYPE=local
STORAGE_LOCAL_PATH=$D/storage
SIGN_IN_PREFILLED=false
IS_MULTIWORKSPACE_ENABLED=false
IS_EMAIL_VERIFICATION_REQUIRED=false
TELEMETRY_ENABLED=false
EMAIL_DRIVER=SMTP
EMAIL_SMTP_HOST=127.0.0.1
EMAIL_SMTP_PORT=25
EMAIL_SMTP_NO_TLS=true
EMAIL_FROM_ADDRESS=twenty@${PRIMARY}
EMAIL_FROM_NAME=Twenty
AI_PROVIDERS='{"maxi":{"npm":"@ai-sdk/openai-compatible","label":"mAxI","baseUrl":"http://127.0.0.1:8093/v1","apiKey":"${AITOKEN}","models":[{"name":"_chat_","label":"mAxI"}]}}'
AI_MODELS_DEFAULT_FAST=maxi/_chat_
AI_MODELS_DEFAULT_SMART=maxi/_chat_
AI_MODELS_DEFAULT_RECOMMENDED=maxi/_chat_
EOF2
chmod 600 $D/env
chown -R admin:admin $D
# As the entrypoint of its image: tables, then the scheduled jobs
cat > $D/install.sh << EOF2
set -a
. $D/env
cd $M/packages/twenty-server
node dist/database/scripts/setup-db.js && node dist/command/command run-instance-commands --force --include-slow && node dist/command/command upgrade && node dist/command/command cron:register:all
EOF2
su admin -c "sh $D/install.sh" > $D/install.log 2>&1 || echo "twenty: installation failed, see $D/install.log"
rm $D/install.sh
systemctl reset-failed twenty.service 2> /dev/null
systemctl start twenty.service
systemctl enable twenty.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/healthz | grep -qE "200" && break
	[ $I -eq 120 ] && echo "twenty: no answer on ${PORT}"
	sleep 1
done
# The first account makes the only workspace and is its admin
ORIGIN="https://twenty.${PRIMARY}"
gql() {
	curl -s -H "Content-Type: application/json" -H "Origin: $ORIGIN" ${1:+-H "Authorization: Bearer $1"} -d @- http://127.0.0.1:${PORT}/metadata | tee -a $D/signup.log
}
TOKEN=$(jq -n --arg e "${EMAIL}" --arg p "${PASSWD}" '{query:"mutation($e:String!,$p:String!){signUp(email:$e,password:$p){tokens{accessOrWorkspaceAgnosticToken{token}}}}", variables:{e:$e,p:$p}}' | gql "" | jq -r '.data.signUp.tokens.accessOrWorkspaceAgnosticToken.token')
TOKEN=$(jq -n '{query:"mutation{signUpInNewWorkspace{loginToken{token}}}"}' | gql "$TOKEN" | jq -r '.data.signUpInNewWorkspace.loginToken.token')
TOKEN=$(jq -n --arg t "${TOKEN}" --arg o "${ORIGIN}" '{query:"mutation($t:String!,$o:String!){getAuthTokensFromLoginToken(loginToken:$t,origin:$o){tokens{accessOrWorkspaceAgnosticToken{token}}}}", variables:{t:$t,o:$o}}' | gql "" | jq -r '.data.getAuthTokensFromLoginToken.tokens.accessOrWorkspaceAgnosticToken.token')
jq -n --arg n "${CLOUDNAME}" '{query:"mutation($n:String!){activateWorkspace(data:{displayName:$n}){id}}", variables:{n:$n}}' | gql "$TOKEN" | grep -q '"activateWorkspace":{"id"' || echo "twenty: admin account failed, see $D/signup.log"
chmod 600 $D/signup.log
# Its first screens (name, mailbox, colleagues), answered
su postgres -c "psql -q -v ON_ERROR_STOP=1 -d twentydb" << EOF2 || echo "twenty: first screens failed"
DELETE FROM core."keyValuePair" WHERE key LIKE 'ONBOARDING_%_PENDING';
UPDATE core."user" SET "firstName" = '${CLOUDNAME}', "lastName" = '';
SELECT format('UPDATE %I."workspaceMember" SET "nameFirstName" = %L, "nameLastName" = %L', schemaname, '${CLOUDNAME}', '') FROM pg_tables WHERE tablename = 'workspaceMember' \\gexec
\q
EOF2
# Automatic login of the admin: the web page asks for the address and the password in several steps. /_twlogin.php (homepage,
# Apache config of the json) gets a login token when mod_app has set Remote-User (the admin only) and gives it to the web app
cat > $D/twlogin.php << 'PHPEOF'
<?php
header("Cache-Control: no-store");
$config = json_decode(@file_get_contents("/disk/admin/modules/_config_/twenty.json"), true);
if (empty($_SERVER["HTTP_REMOTE_USER"]) || empty($config["password"])) {
	header("Location: /");
	exit;
}
$origin = "https://" . $_SERVER["HTTP_HOST"];
$ch = curl_init("http://127.0.0.1:8374/metadata");
curl_setopt_array($ch, [
	CURLOPT_RETURNTRANSFER => true,
	CURLOPT_HTTPHEADER => ["Content-Type: application/json", "Origin: " . $origin],
	CURLOPT_POSTFIELDS => json_encode([
		"query" => 'mutation($e:String!,$p:String!,$o:String!){getLoginTokenFromCredentials(email:$e,password:$p,origin:$o){loginToken{token}}}',
		"variables" => ["e" => $config["email"], "p" => $config["password"], "o" => $origin],
	]),
	CURLOPT_TIMEOUT => 20,
]);
$answer = json_decode(curl_exec($ch), true);
if (curl_getinfo($ch, CURLINFO_RESPONSE_CODE) == 0) {
	// Hibernated: the starting page wakes it and reloads this page
	$_GET["m"] = "twenty";
	$_SERVER["REDIRECT_STATUS"] = "503";
	include "/usr/local/modules/apache2/pages/error.php";
	exit;
}
$token = $answer["data"]["getLoginTokenFromCredentials"]["loginToken"]["token"] ?? "";
header("Location: " . ($token == "" ? "/" : "/verify?loginToken=" . urlencode($token)));
PHPEOF
chown root:root $D/twlogin.php
chmod 644 $D/twlogin.php
systemctl start twentyworker.service
systemctl enable twentyworker.service
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"twentydb\", \"dbuser\":\"twentyuser\", \"dbpass\":\"${DBPASS}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/twenty.json
chown admin:admin /disk/admin/modules/_config_/twenty.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
