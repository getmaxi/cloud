#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset healthchecks##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/healthchecks
M=/usr/local/modules/healthchecks
PORT=8322

systemctl stop healthchecks.service healthchecksalerts.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS healthchecksdb;
DROP USER IF EXISTS healthchecksuser;
CREATE USER healthchecksuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE healthchecksdb OWNER healthchecksuser;
\q
EOF2
rm -rf $D
mkdir -p $D
cat > $D/env << EOF2
DEBUG=False
SECRET_KEY=$(pwgen -s 50 1)
ALLOWED_HOSTS=*
SITE_ROOT=https://healthchecks.${PRIMARY}
SITE_NAME=Healthchecks
REGISTRATION_OPEN=False
DB=postgres
DB_HOST=127.0.0.1
DB_PORT=5432
DB_NAME=healthchecksdb
DB_USER=healthchecksuser
DB_PASSWORD=${DBPASS}
SECURE_PROXY_SSL_HEADER=HTTP_X_FORWARDED_PROTO,https
EMAIL_HOST=127.0.0.1
EMAIL_PORT=25
EMAIL_USE_TLS=False
EMAIL_USE_VERIFICATION=False
DEFAULT_FROM_EMAIL=healthchecks@${PRIMARY}
EOF2
chmod 600 $D/env
chown -R admin:admin $D
su admin -c "cd $M && set -a && . $D/env && venv/bin/python manage.py migrate && venv/bin/python manage.py createsuperuser --email '${EMAIL}' --password '${PASSWD}'" > $D/install.log 2>&1 || echo "healthchecks: install failed, see $D/install.log"
systemctl reset-failed healthchecksalerts.service 2> /dev/null
systemctl enable --now healthchecksalerts.service
systemctl reset-failed healthchecks.service 2> /dev/null
systemctl start healthchecks.service
systemctl enable healthchecks.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/accounts/login/ | grep -qE "200" && break
	[ $I -eq 60 ] && echo "healthchecks: no answer on ${PORT}"
	sleep 1
done
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"healthchecksdb\", \"dbuser\":\"healthchecksuser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/healthchecks.json
chown admin:admin /disk/admin/modules/_config_/healthchecks.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
