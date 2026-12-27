#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset copyparty##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/copyparty
PORT=8301

systemctl stop copyparty.service
rm -rf $D
mkdir -p $D/files $D/hist
# One volume, the files folder, for the admin only
cat > $D/copyparty.conf << EOF2
[global]
  i: 127.0.0.1
  p: ${PORT}
  usernames
  rproxy: 1
  xff-src: 127.0.0.1
  hist: $D/hist
  e2dsa
  e2ts
  no-robots

[accounts]
  ${CLOUDNAME}: ${PASSWD}

[/]
  $D/files
  accs:
    A: ${CLOUDNAME}
EOF2
chmod 600 $D/copyparty.conf
chown -R admin:admin $D
systemctl reset-failed copyparty.service 2> /dev/null
systemctl start copyparty.service
systemctl enable copyparty.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/?h | grep -qE "200|403|401" && break
	[ $I -eq 120 ] && echo "copyparty: no answer on ${PORT}"
	sleep 1
done
echo "{\"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/copyparty.json
chown admin:admin /disk/admin/modules/_config_/copyparty.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
