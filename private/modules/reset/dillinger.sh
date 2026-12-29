#!/bin/sh

if [ "$(id -u)" = "0" ]; then
	echo "You should not be root"
	exit 0
fi

echo "#Reset dillinger##################"
systemctl stop dillinger.service
rm -rf /disk/admin/modules/dillinger
mkdir /disk/admin/modules/dillinger
systemctl start dillinger.service
systemctl enable dillinger.service

exit 0
