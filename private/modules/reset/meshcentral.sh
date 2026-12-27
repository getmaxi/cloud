#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset meshcentral##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/meshcentral
M=/usr/local/modules/meshcentral
PORT=8344

systemctl stop meshcentral.service
rm -rf $D
mkdir -p $D/data $D/files $D/backups
cat > $D/data/config.json << EOF2
{
	"settings": {
		"cert": "meshcentral.${PRIMARY}",
		"port": ${PORT}, "portBind": "127.0.0.1",
		"aliasPort": 443,
		"redirPort": 0,
		"mpsPort": 0,
		"tlsOffload": "127.0.0.1",
		"trustedProxy": "127.0.0.1",
		"selfUpdate": false,
		"autoBackup": false,
		"sessionKey": "$(pwgen -s 48 1)"
	},
	"domains": {
		"": {
			"title": "MeshCentral",
			"newAccounts": false,
			"certUrl": "https://127.0.0.1:443/",
			"allowFraming": false
		}
	},
	"smtp": { "host": "127.0.0.1", "port": 25, "from": "meshcentral@${PRIMARY}", "tls": false }
}
EOF2
chmod 600 $D/data/config.json
chown -R admin:admin $D
MESH="node $M/node_modules/meshcentral/meshcentral.js --datapath $D/data --filespath $D/files"
su admin -c "cd $D && $MESH --createaccount '${CLOUDNAME}' --pass '${PASSWD}' --email '${EMAIL}' --name '${CLOUDNAME}' && $MESH --adminaccount '${CLOUDNAME}'" > $D/install.log 2>&1 || echo "meshcentral: admin account failed, see $D/install.log"
systemctl reset-failed meshcentral.service 2> /dev/null
systemctl start meshcentral.service
systemctl enable meshcentral.service
for I in $(seq 90); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/ | grep -qE "200" && break
	[ $I -eq 90 ] && echo "meshcentral: no answer on ${PORT}"
	sleep 1
done
echo "{\"email\":\"${EMAIL}\", \"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/meshcentral.json
chown admin:admin /disk/admin/modules/_config_/meshcentral.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
