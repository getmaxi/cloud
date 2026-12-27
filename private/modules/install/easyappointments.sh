#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=easyappointments-${VERSION}.zip
WGET https://github.com/alextselegidis/easyappointments/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
unzip -q -o $FILE -d $DIR || exit 1
ln -sfn /disk/admin/modules/easyappointments/config.php $DIR/config.php
mv $DIR/storage $DIR/storage.bak
ln -sfn /disk/admin/modules/easyappointments/storage $DIR/storage
[ -f $DIR/index.php ] || exit 1
