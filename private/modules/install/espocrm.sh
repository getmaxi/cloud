#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=EspoCRM-${VERSION}.zip
WGET https://github.com/espocrm/espocrm/releases/download/${VERSION}/$FILE
rm -rf $DIR /home/ai/build/$MODULE
mkdir -p /home/ai/build/$MODULE
unzip -q $FILE -d /home/ai/build/$MODULE || exit 1
mv /home/ai/build/$MODULE/EspoCRM-* $DIR || exit 1
rm -rf /home/ai/build/$MODULE
mv $DIR/data $DIR/data.bak
ln -sfn /disk/admin/modules/espocrm/data $DIR/data
# Written by the installer and by the customisations of the user
ln -sfn /disk/admin/modules/espocrm/installconfig.php $DIR/install/config.php
mv $DIR/custom $DIR/custom.bak
ln -sfn /disk/admin/modules/espocrm/custom $DIR/custom
mv $DIR/client/custom $DIR/client/custom.bak
ln -sfn /disk/admin/modules/espocrm/clientcustom $DIR/client/custom
[ -f $DIR/public/index.php ] || exit 1
