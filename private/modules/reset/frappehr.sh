#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset frappehr##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
SITE=frappehr.${PRIMARY}
# A second site in the bench of the module erpnext, with its services
D=/disk/admin/modules/erpnext
M=/usr/local/modules/erpnext
PORT=8397
SERVICES="erpnext erpnextsocketio erpnextworker erpnextscheduler"

"$(dirname "$0")/../img.sh" -m erpnext
rm -rf "${D:?}/sites/$SITE"
frappe() {
	(cd $D/sites && set -a && . $D/env && sudo -E -u admin $M/env/bin/python -m frappe.utils.bench_helper frappe "$@")
}
DBROOT=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
# About 8 minutes
frappe new-site "$SITE" --db-type postgres --db-host 127.0.0.1 --db-port 5432 --db-root-username postgres --db-root-password "$DBROOT" --db-name frappehrdb --db-password "$DBPASS" \
	--admin-password "$PASSWD" --install-app erpnext --install-app hrms --force > $D/logs/newsitehr.log 2>&1 || echo "frappehr: site failed, see $D/logs/newsitehr.log"
frappe --site "$SITE" set-config host_name "https://$SITE" > /dev/null
Y=$(date +%Y)
jq -n --arg n "${CLOUDNAME}" --arg y "$Y" --arg tz "$(timedatectl show -P Timezone)" \
	'{args:{language:"English", country:"United States", timezone:$tz, currency:"USD", full_name:$n, email:"", company_name:$n, company_abbr:($n[0:3] | ascii_upcase), chart_of_accounts:"Standard", fy_start_date:($y + "-01-01"), fy_end_date:($y + "-12-31"), setup_demo:0}}' > $D/logs/wizardhr.json
frappe --site "$SITE" execute frappe.desk.page.setup_wizard.setup_wizard.setup_complete --kwargs "$(cat $D/logs/wizardhr.json)" > $D/logs/wizardhr.log 2>&1
grep -q '"status": "ok"' $D/logs/wizardhr.log || echo "frappehr: setup wizard failed, see $D/logs/wizardhr.log"
frappe --site "$SITE" enable-scheduler > /dev/null
systemctl restart $SERVICES
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" -H "Host: $SITE" http://127.0.0.1:${PORT}/login | grep -qE "200" && break
	[ $I -eq 120 ] && echo "frappehr: no answer on ${PORT}"
	sleep 1
done
echo "{\"username\":\"Administrator\", \"password\":\"${PASSWD}\", \"dbname\":\"frappehrdb\", \"dbuser\":\"frappehrdb\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/frappehr.json
chown admin:admin /disk/admin/modules/_config_/frappehr.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
