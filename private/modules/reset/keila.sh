#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset keila##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/keila
M=/usr/local/modules/keila
PORT=8361

systemctl stop keila.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS keiladb;
DROP USER IF EXISTS keilauser;
CREATE USER keilauser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE keiladb OWNER keilauser;
\q
EOF2
rm -rf $D
mkdir -p $D/uploads
cp -a $M/lib/tz-*/priv.bak $D/tz
cat > $D/env << EOF2
HOME=$D
RELEASE_TMP=$D
RELEASE_DISTRIBUTION=none
PORT=${PORT}
DB_URL=postgresql://keilauser:${DBPASS}@127.0.0.1:5432/keiladb
SECRET_KEY_BASE=$(pwgen -s 64 1)
HASHID_SALT=$(pwgen -s 32 1)
URL_HOST=keila.${PRIMARY}
URL_SCHEMA=https
URL_PORT=443
MAILER_TYPE=smtp
MAILER_SMTP_HOST=127.0.0.1
MAILER_SMTP_PORT=25
MAILER_SMTP_FROM_EMAIL=keila@${PRIMARY}
MAILER_SMTP_AUTH_METHOD=none
MAILER_SMTP_TLS_MODE=none
USER_CONTENT_DIR=$D/uploads
DISABLE_REGISTRATION=true
DISABLE_UPDATE_CHECKS=true
EOF2
cp $D/env $D/env.start
# The first start creates the admin with these two
cat >> $D/env << EOF2
KEILA_USER=${EMAIL}
KEILA_PASSWORD=${PASSWD}
EOF2
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed keila.service 2> /dev/null
systemctl start keila.service
systemctl enable keila.service
for I in $(seq 90); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/auth/login | grep -qE "200" && break
	[ $I -eq 90 ] && echo "keila: no answer on ${PORT}"
	sleep 1
done
mv $D/env.start $D/env
chmod 600 $D/env
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"keiladb\", \"dbuser\":\"keilauser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/keila.json
chown admin:admin /disk/admin/modules/_config_/keila.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
