#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset nodered##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/nodered
M=/usr/local/modules/nodered
PORT=8338

systemctl stop nodered.service
rm -rf $D
mkdir -p $D
HASH=$(cd $M/node_modules && node -e 'console.log(require("bcryptjs").hashSync(process.argv[1], 8))' "${PASSWD}")
cat > $D/settings.js << EOF2
module.exports = {
	uiHost: "127.0.0.1",
	uiPort: ${PORT},
	flowFile: "flows.json",
	credentialSecret: "$(pwgen -s 40 1)",
	adminAuth: { type: "credentials", users: [{ username: "${CLOUDNAME}", password: "${HASH}", permissions: "*" }] },
	telemetry: { enabled: false, updateNotification: false },
	editorTheme: { tours: false },
	logging: { console: { level: "warn", metrics: false, audit: false } }
};
EOF2
chmod 600 $D/settings.js
chown -R admin:admin $D
systemctl reset-failed nodered.service 2> /dev/null
systemctl start nodered.service
systemctl enable nodered.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/ | grep -qE "200" && break
	[ $I -eq 60 ] && echo "nodered: no answer on ${PORT}"
	sleep 1
done
echo "{\"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/nodered.json
chown admin:admin /disk/admin/modules/_config_/nodered.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
