#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset homebox##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/homebox
PORT=8308

systemctl stop homebox.service
rm -rf $D
mkdir -p $D/data
cat > $D/env << EOF2
HBOX_MODE=production
HBOX_WEB_HOST=127.0.0.1
HBOX_WEB_PORT=${PORT}
HBOX_STORAGE_CONN_STRING=file://$D
HBOX_STORAGE_PREFIX_PATH=data
HBOX_DATABASE_DRIVER=sqlite3
HBOX_DATABASE_SQLITE_PATH=$D/homebox.db?_pragma=busy_timeout=999&_pragma=journal_mode=WAL&_fk=1&_time_format=sqlite
HBOX_AUTH_API_KEY_PEPPER=$(pwgen -s 48 1)
HBOX_OPTIONS_CHECK_GITHUB_RELEASE=false
HBOX_OPTIONS_HOSTNAME=homebox.${PRIMARY}
HBOX_OPTIONS_ALLOW_REGISTRATION=true
EOF2
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed homebox.service 2> /dev/null
systemctl start homebox.service
systemctl enable homebox.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/api/v1/status | grep -qE "200" && break
	[ $I -eq 120 ] && echo "homebox: no answer on ${PORT}"
	sleep 1
done
# The first account, then no more registration
jq -n --arg e "${EMAIL}" --arg p "${PASSWD}" '{name:"Admin", email:$e, password:$p}' | \
	curl -s -o /dev/null -w "%{http_code}" -H "Content-Type: application/json" -d @- http://127.0.0.1:${PORT}/api/v1/users/register | grep -q "^20" || echo "homebox: admin account failed"
sed -i "s/^HBOX_OPTIONS_ALLOW_REGISTRATION=.*/HBOX_OPTIONS_ALLOW_REGISTRATION=false/" $D/env
systemctl restart homebox.service
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/homebox.json
chown admin:admin /disk/admin/modules/_config_/homebox.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
