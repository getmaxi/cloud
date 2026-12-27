#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset inventree##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/inventree
M=/usr/local/modules/inventree
PORT=8325

systemctl stop inventree.service inventreeworker.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS inventreedb;
DROP USER IF EXISTS inventreeuser;
CREATE USER inventreeuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE inventreedb OWNER inventreeuser;
\q
EOF2
rm -rf $D
mkdir -p $D/static $D/media $D/backup
cp $M/src/backend/InvenTree/config_template.yaml $D/config.yaml
cat > $D/env << EOF2
HOME=$D
INVENTREE_CONFIG_FILE=$D/config.yaml
INVENTREE_STATIC_ROOT=$D/static
INVENTREE_MEDIA_ROOT=$D/media
INVENTREE_BACKUP_DIR=$D/backup
INVENTREE_SECRET_KEY_FILE=$D/secret_key.txt
INVENTREE_OIDC_PRIVATE_KEY_FILE=$D/oidc.pem
INVENTREE_PLUGIN_FILE=$D/plugins.txt
INVENTREE_SITE_URL=https://inventree.${PRIMARY}
INVENTREE_TRUSTED_ORIGINS=https://inventree.${PRIMARY}
INVENTREE_ALLOWED_HOSTS=*
INVENTREE_USE_X_FORWARDED_HOST=True
INVENTREE_USE_X_FORWARDED_PROTO=True
INVENTREE_DEBUG=False
INVENTREE_LOG_LEVEL=WARNING
INVENTREE_TIMEZONE=UTC
INVENTREE_PLUGINS_ENABLED=False
INVENTREE_AUTO_UPDATE=False
INVENTREE_GUNICORN_WORKERS=1
INVENTREE_BACKGROUND_WORKERS=1
INVENTREE_DB_ENGINE=postgresql
INVENTREE_DB_NAME=inventreedb
INVENTREE_DB_HOST=127.0.0.1
INVENTREE_DB_PORT=5432
INVENTREE_DB_USER=inventreeuser
INVENTREE_DB_PASSWORD=${DBPASS}
INVENTREE_EMAIL_HOST=127.0.0.1
INVENTREE_EMAIL_PORT=25
INVENTREE_EMAIL_SENDER=inventree@${PRIMARY}
EOF2
chmod 600 $D/env
chown -R admin:admin $D
chmod 755 $D
su admin -c "cd $M/src/backend/InvenTree && set -a && . $D/env && $M/env/bin/python manage.py migrate --run-syncdb && $M/env/bin/python manage.py collectstatic --no-input --verbosity 0 && DJANGO_SUPERUSER_PASSWORD='${PASSWD}' $M/env/bin/python manage.py createsuperuser --no-input --username '${CLOUDNAME}' --email '${EMAIL}'" > $D/install.log 2>&1 || echo "inventree: install failed, see $D/install.log"
# config.yaml, the keys: not for the others, the folder is open for Apache (static, media)
chmod 600 $D/config.yaml $D/oidc.pem $D/secret_key.txt
# Created by the first login otherwise, and its creation signs everybody out
su admin -c "cd $M/src/backend/InvenTree && set -a && . $D/env && $M/env/bin/python manage.py shell -c \"from common.models import InvenTreeSetting; InvenTreeSetting.set_setting('LOGIN_ENFORCE_MFA', False, None)\"" >> $D/install.log 2>&1 || echo "inventree: settings failed, see $D/install.log"
systemctl reset-failed inventree.service 2> /dev/null
systemctl start inventree.service
systemctl enable inventree.service
for I in $(seq 90); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/api/ | grep -qE "200" && break
	[ $I -eq 90 ] && echo "inventree: no answer on ${PORT}"
	sleep 1
done
# After the server: at the first start they would both create the same OAuth application
systemctl reset-failed inventreeworker.service 2> /dev/null
systemctl enable --now inventreeworker.service
echo "{\"email\":\"${EMAIL}\", \"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\", \"dbname\":\"inventreedb\", \"dbuser\":\"inventreeuser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/inventree.json
chown admin:admin /disk/admin/modules/_config_/inventree.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
