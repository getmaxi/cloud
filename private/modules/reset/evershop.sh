#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset evershop##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
# 8 characters with a letter and a digit for EverShop
PASSWD=$(pwgen -s -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/evershop
M=/usr/local/modules/evershop
PORT=8252

systemctl stop evershop.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS evershopdb;
DROP USER IF EXISTS evershopuser;
CREATE USER evershopuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE evershopdb OWNER evershopuser;
\q
EOF2

rm -rf $D
mkdir -p $D/media
# The absolute URLs of the pages (forms, account, cart API) are built on EVERSHOP_HOME_URL, http://localhost:<PORT> without it
cat > $D/env << EOF2
EVERSHOP_HOME_URL=https://evershop.${PRIMARY}
DB_HOST=127.0.0.1
DB_PORT=5432
DB_NAME=evershopdb
DB_USER=evershopuser
DB_PASSWORD=${DBPASS}
DB_SSLMODE=disable
EOF2
chmod 600 $D/env
chown -R admin:admin $D
# The first start creates the tables (migrations of the core modules)
systemctl reset-failed evershop.service 2> /dev/null
systemctl start evershop.service
systemctl enable evershop.service
for I in $(seq 150); do
	[ "$(curl -s -o /dev/null -w "%{http_code}" http://localhost:${PORT}/admin/login)" = "200" ] && break
	[ $I -eq 150 ] && echo "evershop: no answer on ${PORT}"
	sleep 2
done

# The admin, its password hashed by EverShop (bcrypt of passwordHelper.js), not on a command line
HASH=$(cd $M && PASSWD="$PASSWD" node --input-type=module -e '
import { hashPassword } from "./node_modules/@evershop/evershop/dist/lib/util/passwordHelper.js";
process.stdout.write(hashPassword(process.env.PASSWD));
')
su postgres -c "psql -q -v ON_ERROR_STOP=1 -d evershopdb" << EOF2 || echo "evershop: admin account failed"
INSERT INTO admin_user (status, email, password, full_name) VALUES (true, '${EMAIL}', '${HASH}', 'Admin');
EOF2

echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"evershopdb\", \"dbuser\":\"evershopuser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/evershop.json
chown admin:admin /disk/admin/modules/_config_/evershop.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
