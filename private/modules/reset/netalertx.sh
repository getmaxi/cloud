#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset netalertx##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
PASSWD=$(pwgen -s -c -n 16 1)
TIMEZONE=$(timedatectl show -P Timezone)
D=/disk/admin/modules/netalertx
M=/usr/local/modules/netalertx
PORT=20212

systemctl stop netalertx.service
rm -rf $D
mkdir -p $D/config $D/db $D/log/plugins $D/api
# Its plugins are run by the python3 of the PATH: the one of its environment
cat > $D/env << EOF2
HOME=$D
NETALERTX_APP=$M
NETALERTX_DATA=$D
NETALERTX_CONFIG=$D/config
NETALERTX_DB=$D/db
NETALERTX_LOG=$D/log
NETALERTX_PLUGINS_LOG=$D/log/plugins
PYTHONPATH=$M:$M/server:$M/server/plugins
NETALERTX_API=$D/api
NETALERTX_TMP=$D
PATH=$M/venv/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
EOF2
# SETPWD_*: the login page. The hash is the sha256 of the password, as its settings page does
sed -e "s|^TIMEZONE=.*|TIMEZONE='${TIMEZONE:-UTC}'|" -e "s|^REPORT_DASHBOARD_URL=.*|REPORT_DASHBOARD_URL='https://netalertx.${PRIMARY}'|" -e "/^SETPWD_/d" $M/back/app.conf > $D/config/app.conf
cat >> $D/config/app.conf << EOF2

SETPWD_enable_password=True
SETPWD_password='$(printf "%s" "${PASSWD}" | sha256sum | cut -d " " -f 1)'
EOF2
sqlite3 $D/db/app.db < $M/server/db/schema/app.sql
touch $D/log/app.log $D/log/app_front.log $D/log/app.php_errors.log $D/log/execution_queue.log $D/log/db_is_locked.log $D/log/stdout.log $D/log/stderr.log
chown -R www-data:admin $D
chmod 640 $D/env $D/config/app.conf
systemctl reset-failed netalertx.service 2> /dev/null
systemctl start netalertx.service
systemctl enable netalertx.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/ | grep -qvE "000" && break
	[ $I -eq 120 ] && echo "netalertx: no answer on ${PORT}"
	sleep 1
done
echo "{\"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/netalertx.json
chown admin:admin /disk/admin/modules/_config_/netalertx.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
