#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset postfix##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
echo "${CLOUDNAME}.maxi.cloud" > /etc/mailname
echo "127.0.0.1	smtp.${CLOUDNAME}.maxi.cloud" >> /etc/hosts
sed -i -e "s|^myhostname =.*|myhostname = smtp.${CLOUDNAME}.maxi.cloud|" /etc/postfix/main.cf

exit 0
