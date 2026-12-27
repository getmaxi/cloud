#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset rustdesk##################"
D=/disk/admin/modules/rustdesk

systemctl stop rustdesk.service rustdeskrelay.service
rm -rf $D
mkdir -p $D
chown admin:admin $D
# No web page and no account: the clients take the address of the box as id server and the key below.
# TCP 21115 to 21119 and UDP 21116, on all the addresses: they are reached directly, not through Apache
systemctl reset-failed rustdesk.service rustdeskrelay.service 2> /dev/null
systemctl start rustdesk.service
systemctl enable rustdesk.service rustdeskrelay.service
for I in $(seq 30); do
	[ -s $D/id_ed25519.pub ] && break
	[ $I -eq 30 ] && echo "rustdesk: no key in $D"
	sleep 1
done
# The relay uses the same key
systemctl start rustdeskrelay.service
KEY=$(cat $D/id_ed25519.pub)
jq -n --arg k "${KEY}" '{key:$k}' > /disk/admin/modules/_config_/rustdesk.json
chown admin:admin /disk/admin/modules/_config_/rustdesk.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
