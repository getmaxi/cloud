#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset odoo##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/odoo
M=/usr/local/modules/odoo
PORT=8367

systemctl stop odoo.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS odoodb;
DROP USER IF EXISTS odoouser;
CREATE USER odoouser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE odoodb OWNER odoouser;
\q
EOF2
rm -rf $D
mkdir -p $D/data $D/addons
cat > $D/odoo.conf << EOF2
[options]
http_interface = 127.0.0.1
http_port = ${PORT}
proxy_mode = True
workers = 0
max_cron_threads = 1
db_host = 127.0.0.1
db_port = 5432
db_user = odoouser
db_password = ${DBPASS}
db_name = odoodb
dbfilter = ^odoodb$
list_db = False
admin_passwd = $(pwgen -s 32 1)
data_dir = $D/data
addons_path = $M/odoo/addons,$D/addons
smtp_server = 127.0.0.1
smtp_port = 25
smtp_ssl = False
email_from = odoo@${PRIMARY}
EOF2
chmod 600 $D/odoo.conf
chown -R admin:admin $D
# odoo takes it before the password of its file
unset PGPASSWORD
# Tables without demonstration data, then the admin account and the address of the box
su admin -c "cd $D && HOME=$D $M/venv/bin/odoo -c $D/odoo.conf -i base --without-demo=all --stop-after-init" > $D/install.log 2>&1 || echo "odoo: installation failed, see $D/install.log"
cat > $D/admin.py << EOF2
env.ref("base.user_admin").write({"login": "${EMAIL}", "password": "${PASSWD}", "email": "${EMAIL}", "name": "${CLOUDNAME}"})
env["ir.config_parameter"].set_str("web.base.url", "https://odoo.${PRIMARY}")
env["ir.config_parameter"].set_bool("web.base.url.freeze", True)
env.cr.commit()
EOF2
chown admin:admin $D/admin.py
su admin -c "cd $D && HOME=$D $M/venv/bin/odoo shell -c $D/odoo.conf --no-http < $D/admin.py" >> $D/install.log 2>&1 || echo "odoo: admin account failed, see $D/install.log"
rm $D/admin.py
systemctl reset-failed odoo.service 2> /dev/null
systemctl start odoo.service
systemctl enable odoo.service
for I in $(seq 90); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/web/login | grep -qE "200" && break
	[ $I -eq 90 ] && echo "odoo: no answer on ${PORT}"
	sleep 1
done
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"odoodb\", \"dbuser\":\"odoouser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/odoo.json
chown admin:admin /disk/admin/modules/_config_/odoo.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
