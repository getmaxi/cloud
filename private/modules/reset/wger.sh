#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset wger##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/wger
M=/usr/local/modules/wger
PORT=8323

systemctl stop wger.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS wgerdb;
DROP USER IF EXISTS wgeruser;
CREATE USER wgeruser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE wgerdb OWNER wgeruser;
\q
EOF2
rm -rf $D
mkdir -p $D/media
cat > $D/env << EOF2
DJANGO_SETTINGS_MODULE=settings.main
PYTHONPATH=$M
HOME=$D
DJANGO_DEBUG=False
SECRET_KEY=$(pwgen -s 50 1)
SITE_URL=https://wger.${PRIMARY}
CSRF_TRUSTED_ORIGINS=https://wger.${PRIMARY}
X_FORWARDED_PROTO_HEADER_SET=True
TIME_ZONE=UTC
DJANGO_DB_ENGINE=django.db.backends.postgresql
DJANGO_DB_DATABASE=wgerdb
DJANGO_DB_USER=wgeruser
DJANGO_DB_PASSWORD=${DBPASS}
DJANGO_DB_HOST=127.0.0.1
DJANGO_DB_PORT=5432
DJANGO_CACHE_BACKEND=django_redis.cache.RedisCache
DJANGO_CACHE_LOCATION=redis://127.0.0.1:6379/19
DJANGO_CACHE_TIMEOUT=1296000
DJANGO_CACHE_CLIENT_CLASS=django_redis.client.DefaultClient
DJANGO_MEDIA_ROOT=$D/media
DJANGO_STATIC_ROOT=$M/static.root
ALLOW_GUEST_USERS=False
ALLOW_REGISTRATION=False
ENABLE_EMAIL=False
FROM_EMAIL=wger@${PRIMARY}
EOF2
chmod 600 $D/env
chown -R admin:admin $D
chmod 755 $D
redis-cli -n 19 flushdb > /dev/null
# The fixtures create the account admin/adminadmin: it becomes the one of the user
cat > $D/admin.py << EOF2
from django.contrib.auth.models import User
u = User.objects.get(username="admin")
u.username, u.email = "${CLOUDNAME}", "${EMAIL}"
u.set_password("${PASSWD}")
u.save()
EOF2
su admin -c "cd $M && set -a && . $D/env && .venv/bin/wger bootstrap --no-process-static && .venv/bin/python manage.py migrate && .venv/bin/python manage.py set-site-url && .venv/bin/python manage.py shell < $D/admin.py" > $D/install.log 2>&1 || echo "wger: install failed, see $D/install.log"
rm -f $D/admin.py
systemctl reset-failed wger.service 2> /dev/null
systemctl start wger.service
systemctl enable wger.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/en/user/login | grep -qE "200" && break
	[ $I -eq 60 ] && echo "wger: no answer on ${PORT}"
	sleep 1
done
echo "{\"email\":\"${EMAIL}\", \"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\", \"dbname\":\"wgerdb\", \"dbuser\":\"wgeruser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/wger.json
chown admin:admin /disk/admin/modules/_config_/wger.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
