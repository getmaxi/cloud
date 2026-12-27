#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset etherpad##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/etherpad
PORT=8329

systemctl stop etherpad.service
rm -rf $D
mkdir -p $D/var $D/plugin_packages
echo '{"plugins":[]}' > $D/var/installed_plugins.json
cat > $D/settings.json << EOF2
{
	"title": "Etherpad",
	"publicURL": "https://etherpad.${PRIMARY}",
	"skinName": "colibris",
	"skinVariants": "super-light-toolbar super-light-editor light-background",
	"ip": "127.0.0.1",
	"port": ${PORT},
	"showSettingsInAdminPage": true,
	"authenticationMethod": "apikey",
	"updates": { "tier": "off" },
	"dbType": "sqlite",
	"dbSettings": { "filename": "$D/etherpad.sq3" },
	"requireSession": false,
	"editOnly": false,
	"trustProxy": true,
	"requireAuthentication": false,
	"requireAuthorization": false,
	"socketTransportProtocols": ["websocket", "polling"],
	"users": { "admin": { "password": "${PASSWD}", "is_admin": true } }
}
EOF2
chmod 600 $D/settings.json
chown -R admin:admin $D
AUTH=$(printf 'admin:%s' "${PASSWD}" | base64 -w0)
cat > $D/apache2.conf << EOF2
RequestHeader set Authorization "Basic ${AUTH}" "expr=-n req('Remote-User') && %{REQUEST_URI} =~ m#^/admin#"
EOF2
chown root:root $D/apache2.conf
chmod 600 $D/apache2.conf
# The new secret, also when reset again
systemctl reload apache2.service
systemctl reset-failed etherpad.service 2> /dev/null
systemctl start etherpad.service
systemctl enable etherpad.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/health | grep -qE "200" && break
	[ $I -eq 60 ] && echo "etherpad: no answer on ${PORT}"
	sleep 1
done
echo "{\"username\":\"admin\", \"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/etherpad.json
chown admin:admin /disk/admin/modules/_config_/etherpad.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
