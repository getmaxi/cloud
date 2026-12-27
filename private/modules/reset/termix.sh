#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset termix##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/termix
PORT=30001

systemctl stop termix.service
rm -rf $D
mkdir -p $D/data
cat > $D/env << EOF2
NODE_ENV=production
HOME=$D
DATA_DIR=$D/data
PORT=${PORT}
JWT_SECRET=$(openssl rand -hex 32)
DATABASE_KEY=$(openssl rand -hex 32)
ENCRYPTION_KEY=$(openssl rand -hex 32)
CORS_ALLOWED_ORIGINS=https://termix.${PRIMARY}
EOF2
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed termix.service 2> /dev/null
systemctl start termix.service
systemctl enable termix.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/health | grep -qE "200" && break
	[ $I -eq 60 ] && echo "termix: no answer on ${PORT}"
	sleep 1
done
# The first account is the admin
jq -n --arg n "${CLOUDNAME}" --arg p "${PASSWD}" '{username:$n, password:$p}' | \
	curl -s -o $D/signup.log -w '%{http_code}' -H "Content-Type: application/json" -d @- http://127.0.0.1:${PORT}/users/create | grep -q 200 || echo "termix: admin account failed, see $D/signup.log"
echo "{\"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/termix.json
chown admin:admin /disk/admin/modules/_config_/termix.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
