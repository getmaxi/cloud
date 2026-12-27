#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=linkstack.zip
WGET https://github.com/LinkStackOrg/LinkStack/releases/download/${VERSION}/$FILE
rm -rf $DIR /home/ai/build/$MODULE
mkdir -p /home/ai/build/$MODULE
unzip -q $FILE -d /home/ai/build/$MODULE || exit 1
mv /home/ai/build/$MODULE/linkstack $DIR || exit 1
rm -rf /home/ai/build/$MODULE
# Writable on /disk, seeded by the reset, which does the work of the installer
rm -f $DIR/INSTALLING $DIR/.env
mv $DIR/storage $DIR/storage.bak
mv $DIR/bootstrap/cache $DIR/bootstrap/cache.bak
ln -sfn /disk/admin/modules/linkstack/storage $DIR/storage
ln -sfn /disk/admin/modules/linkstack/bootstrapcache $DIR/bootstrap/cache
ln -sfn /disk/admin/modules/linkstack/env $DIR/.env
mv $DIR/assets/img $DIR/assets/img.bak
ln -sfn /disk/admin/modules/linkstack/img $DIR/assets/img
mv $DIR/assets/linkstack/images $DIR/assets/linkstack/images.bak
ln -sfn /disk/admin/modules/linkstack/images $DIR/assets/linkstack/images
mv $DIR/themes $DIR/themes.bak
ln -sfn /disk/admin/modules/linkstack/themes $DIR/themes
ln -sfn /disk/admin/modules/linkstack/advanced-config.php $DIR/config/advanced-config.php
[ -f $DIR/index.php ] || exit 1
