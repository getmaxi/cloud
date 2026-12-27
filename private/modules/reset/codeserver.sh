#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset codeserver##################"
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/codeserver
PORT=8360

systemctl stop codeserver.service
rm -rf $D
mkdir -p $D/data $D/extensions $D/projects
cat > $D/config.yaml << EOF2
bind-addr: 127.0.0.1:${PORT}
auth: password
password: ${PASSWD}
cert: false
user-data-dir: $D/data
extensions-dir: $D/extensions
disable-telemetry: true
disable-update-check: true
EOF2
chmod 600 $D/config.yaml
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed codeserver.service 2> /dev/null
systemctl start codeserver.service
systemctl enable codeserver.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/healthz | grep -qE "200" && break
	[ $I -eq 60 ] && echo "codeserver: no answer on ${PORT}"
	sleep 1
done
echo "{\"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/codeserver.json
chown admin:admin /disk/admin/modules/_config_/codeserver.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
