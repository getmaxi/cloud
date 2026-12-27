#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset mcpjungle##################"
D=/disk/admin/modules/mcpjungle
PORT=8313

# Development mode: the only one with the dashboard, without accounts. The module is for the admin only
systemctl stop mcpjungle.service
rm -rf $D
mkdir -p $D
chown -R admin:admin $D
systemctl reset-failed mcpjungle.service 2> /dev/null
systemctl start mcpjungle.service
systemctl enable mcpjungle.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/health | grep -qE "200" && break
	[ $I -eq 120 ] && echo "mcpjungle: no answer on ${PORT}"
	sleep 1
done

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
