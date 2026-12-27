#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset hedgedoc##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/hedgedoc
M=/usr/local/modules/hedgedoc
PORT=8333

systemctl stop hedgedoc.service
rm -rf $D
mkdir -p $D/uploads
cat > $D/config.json << EOF2
{ "production": {
	"domain": "hedgedoc.${PRIMARY}",
	"host": "127.0.0.1",
	"port": ${PORT},
	"protocolUseSSL": true,
	"useSSL": false,
	"urlAddPort": false,
	"allowOrigin": ["hedgedoc.${PRIMARY}"],
	"hsts": { "enable": false },
	"csp": { "enable": true, "addDefaults": true, "addDisqus": false, "addGoogleAnalytics": false, "directives": { "scriptSrc": ["'unsafe-inline'"] } },
	"sessionSecret": "$(pwgen -s 48 1)",
	"db": { "dialect": "sqlite", "storage": "$D/hedgedoc.sqlite" },
	"email": true,
	"allowEmailRegister": false,
	"allowAnonymous": false,
	"allowAnonymousEdits": true,
	"allowGravatar": false,
	"defaultPermission": "editable",
	"imageUploadType": "filesystem",
	"uploadsPath": "$D/uploads"
} }
EOF2
chmod 600 $D/config.json
chown -R admin:admin $D
systemctl reset-failed hedgedoc.service 2> /dev/null
systemctl start hedgedoc.service
systemctl enable hedgedoc.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/status | grep -qE "200" && break
	[ $I -eq 60 ] && echo "hedgedoc: no answer on ${PORT}"
	sleep 1
done
su admin -c "cd $M && NODE_ENV=production bin/manage_users --add '${EMAIL}' --pass '${PASSWD}'" > $D/install.log 2>&1 || echo "hedgedoc: admin account failed, see $D/install.log"
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/hedgedoc.json
chown admin:admin /disk/admin/modules/_config_/hedgedoc.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
