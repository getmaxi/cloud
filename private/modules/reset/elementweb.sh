#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset elementweb##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
D=/disk/admin/modules/elementweb

# Client of the tuwunel module, whose API is proxied on this site (/_matrix/) for the automatic login
rm -rf $D
mkdir -p $D
cat > $D/config.json << EOF2
{
	"default_server_config": {
		"m.homeserver": { "base_url": "https://elementweb.${PRIMARY}", "server_name": "tuwunel.${PRIMARY}" }
	},
	"brand": "Element",
	"disable_guests": true,
	"disable_3pid_login": true,
	"disable_custom_urls": false,
	"show_labs_settings": false
}
EOF2
chown -R admin:admin $D
jq '{username, password}' /disk/admin/modules/_config_/tuwunel.json > /disk/admin/modules/_config_/elementweb.json
chown admin:admin /disk/admin/modules/_config_/elementweb.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
