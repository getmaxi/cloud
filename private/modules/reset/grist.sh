#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset grist##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
AITOKEN="grist.$(pwgen -s 32 1)"
D=/disk/admin/modules/grist
PORT=8375

systemctl stop grist.service
rm -rf $D
mkdir -p $D/docs $D/plugins
cat > $D/env << EOF2
NODE_ENV=production
HOME=$D
PORT=${PORT}
GRIST_HOST=127.0.0.1
APP_HOME_URL=https://grist.${PRIMARY}
GRIST_SERVE_SAME_ORIGIN=true
GRIST_SINGLE_ORG=docs
GRIST_ORG_IN_PATH=true
GRIST_IN_SERVICE=true
GRIST_DATA_DIR=$D/docs
GRIST_INST_DIR=$D
GRIST_USER_ROOT=$D
TYPEORM_DATABASE=$D/home.sqlite3
GRIST_SESSION_COOKIE=grist_core
GRIST_SESSION_SECRET=$(pwgen -s 40 1)
GRIST_BOOT_KEY=$(pwgen -s 40 1)
# The formulas: pyodide, no gVisor in the containers of the box
GRIST_SANDBOX_FLAVOR=pyodide
GRIST_ALLOW_AUTOMATIC_VERSION_CHECKING=false
GRIST_TELEMETRY_LEVEL=off
# The admin is signed in by the Remote-User header of mod_app (Apache config of the json), the others are visitors
GRIST_ADMIN_EMAIL=${CLOUDNAME}@maxi.cloud
GRIST_FORWARD_AUTH_HEADER=Remote-User
GRIST_IGNORE_SESSION=true
GRIST_ANON_PLAYGROUND=false
ASSISTANT_CHAT_COMPLETION_ENDPOINT=http://127.0.0.1:8093/v1/chat/completions
ASSISTANT_API_KEY=${AITOKEN}
ASSISTANT_MODEL=_chat_
EOF2
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed grist.service 2> /dev/null
systemctl start grist.service
systemctl enable grist.service
for I in $(seq 90); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/status | grep -qE "200" && break
	[ $I -eq 90 ] && echo "grist: no answer on ${PORT}"
	sleep 1
done
echo "{\"username\":\"${CLOUDNAME}\", \"email\":\"${CLOUDNAME}@maxi.cloud\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/grist.json
chown admin:admin /disk/admin/modules/_config_/grist.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
