#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset spree##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/spree
M=/usr/local/modules/spree
PORT=8253

systemctl stop spree.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS spreedb;
DROP USER IF EXISTS spreeuser;
CREATE USER spreeuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE spreedb OWNER spreeuser;
\q
EOF2

rm -rf $D
mkdir -p $D/tmp $D/log $D/storage
# SSL assumed (the URLs it builds, images of the API payloads included, are https), not forced: no redirection nor secure
# cookies on http://<ip>:<port>. Mails through the local postfix
cat > $D/env << EOF2
DATABASE_URL=postgres://spreeuser:${DBPASS}@127.0.0.1:5432/spreedb
SECRET_KEY_BASE=$(pwgen -s 128 1)
JWT_SECRET_KEY=$(pwgen -s 64 1)
ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY=$(pwgen -s 32 1)
ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY=$(pwgen -s 32 1)
ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT=$(pwgen -s 32 1)
RAILS_ASSUME_SSL=true
RAILS_FORCE_SSL=false
SPREE_HOST=spree.${PRIMARY}
SMTP_HOST=127.0.0.1
SMTP_PORT=25
SMTP_FROM_ADDRESS=spree@${PRIMARY}
EOF2
chmod 600 $D/env
chown -R admin:admin $D

# Tables, seed and the admin (Spree::Seeds::AdminUser with ADMIN_EMAIL and ADMIN_PASSWORD), as the entrypoint of the image
cd $M
set -a
. $D/env
set +a
export PATH=/usr/local/ruby-4.0/bin:$PATH HOME=$D RAILS_ENV=production ADMIN_EMAIL="${EMAIL}" ADMIN_PASSWORD="${PASSWD}"
sudo -u admin --preserve-env=PATH,HOME,RAILS_ENV,DATABASE_URL,SECRET_KEY_BASE,JWT_SECRET_KEY,ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY,ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY,ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT,SPREE_HOST,ADMIN_EMAIL,ADMIN_PASSWORD \
	./bin/rails db:prepare > /tmp/reset-spree-${DATE}.log 2>&1 || echo "spree: database failed, see /tmp/reset-spree-${DATE}.log"
unset ADMIN_PASSWORD
# Migrated at this version (spree.service migrates again when the module's Gemfile.lock changes)
cp $M/Gemfile.lock $D/migrated.lock
chown admin:admin $D/migrated.lock
systemctl reset-failed spree.service 2> /dev/null
systemctl start spree.service
systemctl enable spree.service
for I in $(seq 120); do
	[ "$(curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/up)" = "200" ] && break
	[ $I -eq 120 ] && echo "spree: no answer on ${PORT}"
	sleep 2
done

echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"spreedb\", \"dbuser\":\"spreeuser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/spree.json
chown admin:admin /disk/admin/modules/_config_/spree.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
