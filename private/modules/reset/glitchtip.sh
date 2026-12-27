#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset glitchtip##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/glitchtip
M=/usr/local/modules/glitchtip
PORT=8413

systemctl stop glitchtip.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS glitchtipdb;
DROP USER IF EXISTS glitchtipuser;
CREATE USER glitchtipuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE glitchtipdb OWNER glitchtipuser;
\q
EOF2
su postgres -c "psql -q -d glitchtipdb" << EOF2
CREATE EXTENSION IF NOT EXISTS pg_trgm;
EOF2
redis-cli -n 44 FLUSHDB > /dev/null
rm -rf $D
mkdir -p $D/uploads $D/tmp
cat > $D/env << EOF2
HOME=$D
PATH=$M/.venv/bin:/usr/local/bin:/usr/bin:/bin
PYTHONUNBUFFERED=1
PYTHONDONTWRITEBYTECODE=1
SECRET_KEY=$(pwgen -s 50 1)
GLITCHTIP_DOMAIN=https://glitchtip.${PRIMARY}
CSRF_TRUSTED_ORIGINS=https://glitchtip.${PRIMARY}
DATABASE_URL=postgres://glitchtipuser:${DBPASS}@127.0.0.1:5432/glitchtipdb
VALKEY_URL=redis://127.0.0.1:6379/44
EMAIL_URL=smtp://127.0.0.1:25
DEFAULT_FROM_EMAIL=glitchtip@${PRIMARY}
ENABLE_USER_REGISTRATION=false
ENABLE_ORGANIZATION_CREATION=false
GLITCHTIP_ENABLE_DUCKDB=false
DUCKDB_TEMP_DIRECTORY=$D/tmp
EOF2
chmod 600 $D/env
chown -R admin:admin $D
su admin -c "cd $M && set -a && . $D/env && python manage.py init_database && DJANGO_SUPERUSER_PASSWORD='${PASSWD}' python manage.py createsuperuser --no-input --email '${EMAIL}'" > $D/install.log 2>&1 || echo "glitchtip: install failed, see $D/install.log"
# The first organization, else an empty page
(cd $M && set -a && . $D/env && ORG="${CLOUDNAME}" /usr/sbin/runuser -u admin -- python manage.py shell -c 'import os
from apps.organizations_ext.models import Organization
from apps.users.models import User
Organization.objects.create(name=os.environ["ORG"]).add_user(User.objects.get())') >> $D/install.log 2>&1 || echo "glitchtip: organization failed, see $D/install.log"
systemctl reset-failed glitchtip.service 2> /dev/null
systemctl start glitchtip.service
systemctl enable glitchtip.service
for I in $(seq 90); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/login | grep -q "200" && break
	[ $I -eq 90 ] && echo "glitchtip: no answer on ${PORT}"
	sleep 1
done
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"glitchtipdb\", \"dbuser\":\"glitchtipuser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/glitchtip.json
chown admin:admin /disk/admin/modules/_config_/glitchtip.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
