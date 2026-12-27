#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset brightbeanstudio##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/brightbeanstudio
M=/usr/local/modules/brightbeanstudio
PORT=8347

systemctl stop brightbeanstudio.service brightbeanstudioworker.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS brightbeanstudiodb;
DROP USER IF EXISTS brightbeanstudiouser;
CREATE USER brightbeanstudiouser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE brightbeanstudiodb OWNER brightbeanstudiouser;
\q
EOF2
rm -rf $D
mkdir -p $D/media
cat > $D/env << EOF2
DJANGO_SETTINGS_MODULE=config.settings.production
HOME=$D
SECRET_KEY=$(pwgen -s 50 1)
ENCRYPTION_KEY_SALT=$(pwgen -s 32 1)
DEBUG=false
ALLOWED_HOSTS=*
APP_URL=https://brightbeanstudio.${PRIMARY}
CSRF_TRUSTED_ORIGINS=https://brightbeanstudio.${PRIMARY}
SIGNUP_MODE=closed
DATABASE_URL=postgres://brightbeanstudiouser:${DBPASS}@127.0.0.1:5432/brightbeanstudiodb
STORAGE_BACKEND=local
MEDIA_ROOT=$D/media
SERVE_MEDIA=true
EMAIL_BACKEND_TYPE=smtp
EMAIL_HOST=127.0.0.1
EMAIL_PORT=25
EMAIL_USE_TLS=false
DEFAULT_FROM_EMAIL=brightbeanstudio@${PRIMARY}
EOF2
chmod 600 $D/env
chown -R admin:admin $D
chmod 755 $D
su admin -c "cd $M && set -a && . $D/env && venv/bin/python manage.py migrate && DJANGO_SUPERUSER_PASSWORD='${PASSWD}' venv/bin/python manage.py createsuperuser --no-input --email '${EMAIL}'" > $D/install.log 2>&1 || echo "brightbeanstudio: install failed, see $D/install.log"
systemctl reset-failed brightbeanstudioworker.service 2> /dev/null
systemctl enable --now brightbeanstudioworker.service
systemctl reset-failed brightbeanstudio.service 2> /dev/null
systemctl start brightbeanstudio.service
systemctl enable brightbeanstudio.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/accounts/login/ | grep -qE "200|301" && break
	[ $I -eq 60 ] && echo "brightbeanstudio: no answer on ${PORT}"
	sleep 1
done
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"brightbeanstudiodb\", \"dbuser\":\"brightbeanstudiouser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/brightbeanstudio.json
chown admin:admin /disk/admin/modules/_config_/brightbeanstudio.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
