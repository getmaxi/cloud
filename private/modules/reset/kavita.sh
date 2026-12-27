#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset kavita##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/kavita
PORT=8318

systemctl stop kavita.service
rm -rf $D
mkdir -p $D/books $D/config
cat > $D/config/appsettings.json << EOF2
{
	"TokenKey": "$(openssl rand -base64 256 | tr -d '\n')",
	"Port": ${PORT},
	"IpAddresses": "127.0.0.1",
	"BaseUrl": "/",
	"Cache": 75
}
EOF2
chmod 600 $D/config/appsettings.json
chown -R admin:admin $D
systemctl reset-failed kavita.service 2> /dev/null
systemctl start kavita.service
systemctl enable kavita.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/api/health | grep -qE "200" && break
	[ $I -eq 120 ] && echo "kavita: no answer on ${PORT}"
	sleep 1
done
# The first account is the admin. Libraries: $D/books for the start
jq -n --arg u "${CLOUDNAME}" --arg e "${EMAIL}" --arg p "${PASSWD}" '{username:$u, email:$e, password:$p}' | \
	curl -s -o /dev/null -w "%{http_code}" -H "Content-Type: application/json" -d @- http://127.0.0.1:${PORT}/api/account/register | grep -q "^200" || echo "kavita: admin account failed"
echo "{\"email\":\"${EMAIL}\", \"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/kavita.json
chown admin:admin /disk/admin/modules/_config_/kavita.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
