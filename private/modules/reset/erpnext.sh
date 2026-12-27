#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset erpnext##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
SITE=erpnext.${PRIMARY}
D=/disk/admin/modules/erpnext
M=/usr/local/modules/erpnext
PORT=8397
PORTIO=8398
SERVICES="erpnext erpnextsocketio erpnextworker erpnextscheduler"

systemctl stop $SERVICES
# The site of the module frappehr, in the same bench, is kept
mkdir -p $D/sites $D/logs $D/config/pids
rm -rf "${D:?}/sites/$SITE" $D/sites/assets
cp -a $M/sites.bak/apps.txt $M/sites.bak/apps.json $M/sites.bak/assets $D/sites/
redis-cli -n 38 flushdb > /dev/null
redis-cli -n 39 flushdb > /dev/null
# Each site is the folder of its host name
cat > $D/sites/common_site_config.json << EOF2
{
	"db_type": "postgres",
	"db_host": "127.0.0.1",
	"db_port": 5432,
	"redis_cache": "redis://127.0.0.1:6379/38",
	"redis_queue": "redis://127.0.0.1:6379/39",
	"redis_socketio": "redis://127.0.0.1:6379/38",
	"webserver_port": ${PORT},
	"socketio_port": ${PORTIO},
	"use_redis_auth": false,
	"mail_server": "127.0.0.1",
	"mail_port": 25,
	"use_tls": 0,
	"auto_email_id": "erpnext@${PRIMARY}",
	"disable_website_cache": false
}
EOF2
cat > $D/env << EOF2
HOME=$D
PATH=$M/env/bin:/usr/local/bin:/usr/bin:/bin
PYTHONUNBUFFERED=1
SITES_PATH=$D/sites
FRAPPE_BENCH_ROOT=$M
FRAPPE_STREAM_LOGGING=1
EOF2
chown -R admin:admin $D
frappe() {
	(cd $D/sites && set -a && . $D/env && sudo -E -u admin $M/env/bin/python -m frappe.utils.bench_helper frappe "$@")
}
DBROOT=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
# About 5 minutes
frappe new-site "$SITE" --db-type postgres --db-host 127.0.0.1 --db-port 5432 --db-root-username postgres --db-root-password "$DBROOT" --db-name erpnextdb --db-password "$DBPASS" \
	--admin-password "$PASSWD" --install-app erpnext --force > $D/logs/newsite.log 2>&1 || echo "erpnext: site failed, see $D/logs/newsite.log"
frappe --site "$SITE" set-config host_name "https://$SITE" > /dev/null
# The setup wizard: company and chart of accounts
Y=$(date +%Y)
jq -n --arg n "${CLOUDNAME}" --arg y "$Y" --arg tz "$(timedatectl show -P Timezone)" \
	'{args:{language:"English", country:"United States", timezone:$tz, currency:"USD", full_name:$n, email:"", company_name:$n, company_abbr:($n[0:3] | ascii_upcase), chart_of_accounts:"Standard", fy_start_date:($y + "-01-01"), fy_end_date:($y + "-12-31"), setup_demo:0}}' > $D/logs/wizard.json
frappe --site "$SITE" execute frappe.desk.page.setup_wizard.setup_wizard.setup_complete --kwargs "$(cat $D/logs/wizard.json)" > $D/logs/wizard.log 2>&1
grep -q '"status": "ok"' $D/logs/wizard.log || echo "erpnext: setup wizard failed, see $D/logs/wizard.log"
frappe --site "$SITE" enable-scheduler > /dev/null
systemctl reset-failed $SERVICES 2> /dev/null
systemctl start $SERVICES
systemctl enable $SERVICES
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" -H "Host: $SITE" http://127.0.0.1:${PORT}/login | grep -qE "200" && break
	[ $I -eq 120 ] && echo "erpnext: no answer on ${PORT}"
	sleep 1
done
echo "{\"username\":\"Administrator\", \"password\":\"${PASSWD}\", \"dbname\":\"erpnextdb\", \"dbuser\":\"erpnextdb\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/erpnext.json
chown admin:admin /disk/admin/modules/_config_/erpnext.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
