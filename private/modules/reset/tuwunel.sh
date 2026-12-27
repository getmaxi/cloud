#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset tuwunel##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/tuwunel
PORT=8312

systemctl stop tuwunel.service
rm -rf $D
mkdir -p $D/db
TOKEN=$(pwgen -s 32 1)
# Matrix homeserver, elementweb is its web client. Registration open with a token only for the time of the first account
cat > $D/tuwunel.toml << EOF2
[global]
server_name = "tuwunel.${PRIMARY}"
database_path = "$D/db"
address = ["127.0.0.1"]
port = ${PORT}
max_request_size = 104857600
allow_registration = true
registration_token = "${TOKEN}"
allow_federation = true
allow_check_for_updates = false
log = "warn"

[global.well_known]
server = "tuwunel.${PRIMARY}:443"
EOF2
chmod 600 $D/tuwunel.toml
chown -R admin:admin $D
systemctl reset-failed tuwunel.service 2> /dev/null
systemctl start tuwunel.service
systemctl enable tuwunel.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/_matrix/client/versions | grep -qE "200" && break
	[ $I -eq 120 ] && echo "tuwunel: no answer on ${PORT}"
	sleep 1
done
API=http://127.0.0.1:${PORT}/_matrix/client/v3/register
SESSION=$(curl -s -H "Content-Type: application/json" -d "{\"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\"}" $API | jq -r ".session // empty")
curl -s -H "Content-Type: application/json" -d "{\"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\", \"inhibit_login\":true, \"auth\":{\"type\":\"m.login.registration_token\", \"token\":\"${TOKEN}\", \"session\":\"${SESSION}\"}}" $API | \
	jq -e ".user_id" > /dev/null || echo "tuwunel: admin account failed"
sed -i -e "s/^allow_registration = .*/allow_registration = false/" -e "/^registration_token/d" $D/tuwunel.toml
systemctl restart tuwunel.service
echo "{\"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/tuwunel.json
chown admin:admin /disk/admin/modules/_config_/tuwunel.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
