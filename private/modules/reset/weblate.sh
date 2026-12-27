#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset weblate##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
AITOKEN="weblate.$(pwgen -s 32 1)"
D=/disk/admin/modules/weblate
M=/usr/local/modules/weblate
PORT=8324

systemctl stop weblate.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS weblatedb;
DROP USER IF EXISTS weblateuser;
CREATE USER weblateuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE weblatedb OWNER weblateuser;
\q
EOF2
su postgres -c "psql -q -d weblatedb" << EOF2
CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE EXTENSION IF NOT EXISTS btree_gin;
EOF2
rm -rf $D
mkdir -p $D/data $D/cache
cat > $D/env << EOF2
DJANGO_SETTINGS_MODULE=weblate.settings_docker
HOME=$D/data
PYTHONPATH=$D/python
WEBLATE_DATA_DIR=$D/data
WEBLATE_CACHE_DIR=$D/cache
WEBLATE_SECRET_KEY=$(pwgen -s 50 1)
WEBLATE_DEBUG=0
WEBLATE_SITE_TITLE=Weblate
WEBLATE_SITE_DOMAIN=weblate.${PRIMARY}
WEBLATE_ALLOWED_HOSTS=*
WEBLATE_ENABLE_HTTPS=1
WEBLATE_SECURE_PROXY_SSL_HEADER=HTTP_X_FORWARDED_PROTO,https
WEBLATE_ADMIN_NAME=${CLOUDNAME}
WEBLATE_ADMIN_EMAIL=${EMAIL}
WEBLATE_SERVER_EMAIL=weblate@${PRIMARY}
WEBLATE_DEFAULT_FROM_EMAIL=weblate@${PRIMARY}
WEBLATE_EMAIL_HOST=127.0.0.1
WEBLATE_EMAIL_PORT=25
WEBLATE_EMAIL_USE_TLS=0
WEBLATE_EMAIL_USE_SSL=0
WEBLATE_REGISTRATION_OPEN=0
WEBLATE_CELERY_EAGER=1
WEBLATE_LOGLEVEL=WARNING
POSTGRES_HOST=127.0.0.1
POSTGRES_PORT=5432
POSTGRES_DB=weblatedb
POSTGRES_DATABASE=weblatedb
POSTGRES_USER=weblateuser
POSTGRES_PASSWORD=${DBPASS}
REDIS_HOST=127.0.0.1
REDIS_PORT=6379
REDIS_DB=20
EOF2
chmod 600 $D/env
chown -R admin:admin $D
chmod 755 $D $D/cache
# The settings of the docker image want a (possibly empty) module of customizations
mkdir -p $D/python/customize
touch $D/python/customize/__init__.py $D/python/customize/models.py
chown -R admin:admin $D/python
redis-cli -n 20 flushdb > /dev/null
su admin -c "cd $D && set -a && . $D/env && export WEBLATE_EMAIL_BACKEND=django.core.mail.backends.dummy.EmailBackend && $M/bin/weblate migrate && $M/bin/weblate collectstatic --noinput && $M/bin/weblate compress --force; $M/bin/weblate createadmin --username '${CLOUDNAME}' --email '${EMAIL}' --password '${PASSWD}' --name '${CLOUDNAME}'" > $D/install.log 2>&1 || echo "weblate: install failed, see $D/install.log"
# Automatic suggestions by the AI. Not by install_machinery: it asks the provider for a translation first, which needs the internet
cat > $D/ai.py << EOF2
from weblate.machinery.models import MachineryInstallation
MachineryInstallation.objects.bulk_create([MachineryInstallation(engine="openai", slug="", configuration={"key": "${AITOKEN}", "base_url": "http://127.0.0.1:8093/v1", "model": "custom", "custom_model": "_chat_"})])
EOF2
chown admin:admin $D/ai.py
su admin -c "cd $D && set -a && . $D/env && $M/bin/weblate shell < $D/ai.py" >> $D/install.log 2>&1 || echo "weblate: AI provider failed, see $D/install.log"
rm $D/ai.py
systemctl reset-failed weblate.service 2> /dev/null
systemctl start weblate.service
systemctl enable weblate.service
for I in $(seq 90); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/accounts/login/ | grep -qE "200|301|302" && break
	[ $I -eq 90 ] && echo "weblate: no answer on ${PORT}"
	sleep 1
done
echo "{\"email\":\"${EMAIL}\", \"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\", \"dbname\":\"weblatedb\", \"dbuser\":\"weblateuser\", \"dbpass\":\"${DBPASS}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/weblate.json
chown admin:admin /disk/admin/modules/_config_/weblate.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
