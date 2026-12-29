#!/bin/sh

if [ "$(id -u)" = "0" ]; then
	echo "You should not be root"
	exit 0
fi

echo "#Reset promptfoo##################"
systemctl stop promptfoo.service
rm -rf /disk/admin/modules/promptfoo
mkdir /disk/admin/modules/promptfoo
systemctl start promptfoo.service
systemctl enable promptfoo.service

exit 0
