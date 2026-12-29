#!/bin/sh

if [ "$(id -u)" = "0" ]; then
	echo "You should not be root"
	exit 0
fi

echo "#Reset openfang##################"
systemctl stop openfang.service
rm -rf /disk/admin/modules/openfang
mkdir /disk/admin/modules/openfang
cd /disk/admin/modules/openfang
openfang init
systemctl start openfang.service
systemctl enable openfang.service

exit 0
