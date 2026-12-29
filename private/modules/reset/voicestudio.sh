#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset voicestudio##################"
D=/disk/admin/modules/voicestudio

systemctl stop voicestudio.service
rm -rf $D
# data: database, voices, outputs, jobs; hf: the models, downloaded at their first use
mkdir -p $D/data $D/hf
chown -R admin:admin $D
systemctl reset-failed voicestudio.service 2> /dev/null
systemctl start voicestudio.service
systemctl enable voicestudio.service

exit 0
