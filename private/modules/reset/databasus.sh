#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset databasus##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/databasus
M=/usr/local/modules/databasus
PORT=4005

systemctl stop databasus.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS databasusdb;
DROP USER IF EXISTS databasususer;
CREATE USER databasususer WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE databasusdb OWNER databasususer;
\q
EOF2
rm -rf $D
# It takes its web app and tools from the working directory, and puts databasus-data beside the first folder with a go.mod
mkdir -p $D/app $D/ui
touch $D/app/go.mod
cp -a $M/ui/build $D/ui/build
ln -s ../ui $D/app/ui
ln -s $M/assets $D/app/assets
cat > $D/ui/build/runtime-config.js << EOF2
window.__RUNTIME_CONFIG__ = {IS_EMAIL_CONFIGURED:"true"};
EOF2
cat > $D/env << EOF2
ENV_MODE=production
# Its server, not its desktop application
DATABASUS_INSTALLATION=docker
DATABASE_DSN="host=127.0.0.1 port=5432 user=databasususer password=${DBPASS} dbname=databasusdb sslmode=disable"
DATABASUS_URL=https://databasus.${PRIMARY}
IS_DISABLE_ANONYMOUS_TELEMETRY=true
SMTP_HOST=127.0.0.1
SMTP_PORT=25
SMTP_FROM=databasus@${PRIMARY}
SMTP_INSECURE_SKIP_VERIFY=true
EOF2
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed databasus.service 2> /dev/null
systemctl start databasus.service
systemctl enable databasus.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/ | grep -qE "200" && break
	[ $I -eq 60 ] && echo "databasus: no answer on ${PORT}"
	sleep 1
done
# The first account is the administrator, then the registration is closed
API=http://127.0.0.1:${PORT}/api/v1
jq -n --arg n "${CLOUDNAME}" --arg e "${EMAIL}" --arg p "${PASSWD}" '{name:$n, email:$e, password:$p}' > $D/user.json
curl -s -o /dev/null -H "Content-Type: application/json" -d @$D/user.json $API/users
jq '{email, password}' $D/user.json | curl -s -o /dev/null -c $D/jar -H "Content-Type: application/json" -d @- $API/sessions
curl -s -b $D/jar -X PUT -H "Content-Type: application/json" -d '{"isAllowExternalRegistrations":false, "isAllowMemberInvitations":false, "isMemberAllowedToCreateWorkspaces":false, "twoFactorRequirement":"OFF"}' $API/instance-settings | \
	jq -e ".isAllowExternalRegistrations == false" > /dev/null || echo "databasus: admin account failed"
rm -f $D/user.json $D/jar
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"databasusdb\", \"dbuser\":\"databasususer\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/databasus.json
chown admin:admin /disk/admin/modules/_config_/databasus.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
