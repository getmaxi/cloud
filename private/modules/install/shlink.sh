#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=shlink${VERSION#v}_php8.4_dist.zip
WGET https://github.com/shlinkio/shlink/releases/download/${VERSION}/$FILE
rm -rf $DIR /home/ai/build/$MODULE
mkdir -p /home/ai/build/$MODULE
unzip -q $FILE -d /home/ai/build/$MODULE || exit 1
mv /home/ai/build/$MODULE/shlink* $DIR || exit 1
rm -rf /home/ai/build/$MODULE
# Writable on /disk, seeded by the reset
mv $DIR/data $DIR/data.bak
ln -sfn /disk/admin/modules/shlink/data $DIR/data
ln -sfn /disk/admin/modules/shlink/params.php $DIR/config/params/shlink.php
# Its web client, on the same site: the shortener itself has no page
CLIENT=4.9.1
FILE=shlink-web-client_${CLIENT}_dist.zip
cd /home/ai/build
WGET https://github.com/shlinkio/shlink-web-client/releases/download/v${CLIENT}/$FILE
unzip -q $FILE -d /home/ai/build/$MODULE || exit 1
rm -f /home/ai/build/$MODULE/*/service-worker.js
cp -a /home/ai/build/$MODULE/shlink-web-client*/. $DIR/public/ || exit 1
rm -rf /home/ai/build/$MODULE
ln -sfn /disk/admin/modules/shlink/servers.json $DIR/public/servers.json
[ -f $DIR/public/index.html ] && [ -f $DIR/public/index.php ] || exit 1
[ -f $DIR/bin/cli ] || exit 1
