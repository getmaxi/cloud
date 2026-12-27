#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset languagetool##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
D=/disk/admin/modules/languagetool
PORT=8356

systemctl stop languagetool.service
rm -rf $D
mkdir -p $D
chown -R admin:admin $D
# No account and no web page: https://languagetool.${PRIMARY}/v2 is the server to give to the add-on of the browser
systemctl reset-failed languagetool.service 2> /dev/null
systemctl start languagetool.service
systemctl enable languagetool.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/v2/languages | grep -qE "200" && break
	[ $I -eq 60 ] && echo "languagetool: no answer on ${PORT}"
	sleep 1
done

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
