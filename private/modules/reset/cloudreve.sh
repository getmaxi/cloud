#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset cloudreve##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/cloudreve
PORT=8305

systemctl stop cloudreve.service
rm -rf $D
mkdir -p $D/data
cat > $D/conf.ini << EOF2
[System]
Mode = master
Listen = 127.0.0.1:${PORT}
SessionSecret = $(pwgen -s 64 1)
HashIDSalt = $(pwgen -s 64 1)

[Database]
Type = sqlite
DBFile = $D/data/cloudreve.db
EOF2
chmod 600 $D/conf.ini
chown -R admin:admin $D
systemctl reset-failed cloudreve.service 2> /dev/null
systemctl start cloudreve.service
systemctl enable cloudreve.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/api/v4/site/ping | grep -qE "200" && break
	[ $I -eq 120 ] && echo "cloudreve: no answer on ${PORT}"
	sleep 1
done
# The first registered account is the admin, then no more registration
API=http://127.0.0.1:${PORT}/api/v4
jq -n --arg e "${EMAIL}" --arg p "${PASSWD}" '{email:$e, password:$p, language:"en-US"}' > $D/login.json
curl -s -H "Content-Type: application/json" -d @$D/login.json $API/user | jq -e ".code == 0" > /dev/null || echo "cloudreve: admin account failed"
TOKEN=$(curl -s -H "Content-Type: application/json" -d @$D/login.json $API/session/token | jq -r ".data.token.access_token // empty")
curl -s -X PATCH -H "Authorization: Bearer ${TOKEN}" -H "Content-Type: application/json" -d "{\"settings\":{\"register_enabled\":\"0\", \"siteURL\":\"https://cloudreve.${PRIMARY}\"}}" $API/admin/settings | \
	jq -e ".code == 0" > /dev/null || echo "cloudreve: settings failed"
rm -f $D/login.json
# The first step of the login sends the email in the url, where mod_app does not replace its placeholder
cat > $D/apache2.conf << EOF2
RewriteCond %{QUERY_STRING} ^email=_app_(@|%40)maxi.cloud$
RewriteRule ^/?api/v4/session/prepare$ http://127.0.0.1:${PORT}/api/v4/session/prepare?email=${EMAIL} [P,L]
EOF2
chown root:root $D/apache2.conf
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/cloudreve.json
chown admin:admin /disk/admin/modules/_config_/cloudreve.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
