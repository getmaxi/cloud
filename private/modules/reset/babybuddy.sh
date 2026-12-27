#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset babybuddy##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/babybuddy
M=/usr/local/modules/babybuddy
PORT=8321

systemctl stop babybuddy.service
rm -rf $D
mkdir -p $D/data $D/media
cat > $D/env << EOF2
DJANGO_SETTINGS_MODULE=babybuddy.settings.base
SECRET_KEY=$(pwgen -s 50 1)
ALLOWED_HOSTS=*
CSRF_TRUSTED_ORIGINS=https://babybuddy.${PRIMARY}
SECURE_PROXY_SSL_HEADER=True
EMAIL_HOST=127.0.0.1
EMAIL_PORT=25
EMAIL_FROM=babybuddy@${PRIMARY}
EOF2
chmod 600 $D/env
chown -R admin:admin $D
# The migration creates the account admin/admin: it becomes the one of the user
cat > $D/admin.py << EOF2
from django.contrib.auth import get_user_model
u = get_user_model().objects.get(username="admin")
u.username, u.email = "${CLOUDNAME}", "${EMAIL}"
u.set_password("${PASSWD}")
u.save()
EOF2
su admin -c "cd $M && set -a && . $D/env && venv/bin/python manage.py migrate && venv/bin/python manage.py createcachetable && venv/bin/python manage.py shell < $D/admin.py" > $D/install.log 2>&1 || echo "babybuddy: install failed, see $D/install.log"
rm -f $D/admin.py
systemctl reset-failed babybuddy.service 2> /dev/null
systemctl start babybuddy.service
systemctl enable babybuddy.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/login/ | grep -qE "200" && break
	[ $I -eq 60 ] && echo "babybuddy: no answer on ${PORT}"
	sleep 1
done
echo "{\"email\":\"${EMAIL}\", \"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/babybuddy.json
chown admin:admin /disk/admin/modules/_config_/babybuddy.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
