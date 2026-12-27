#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=matomo-${VERSION}.tar.gz
WGET https://github.com/matomo-org/matomo/releases/download/${VERSION}/$FILE
rm -rf $DIR /home/ai/build/$MODULE
mkdir -p /home/ai/build/$MODULE
tar -xzf $FILE -C /home/ai/build/$MODULE || exit 1
mv /home/ai/build/$MODULE/matomo $DIR || exit 1
rm -rf /home/ai/build/$MODULE
cd $DIR
# config/ and tmp/ are writable on /disk, seeded by the reset
mv config config.bak
rm -rf tmp
ln -sf /disk/admin/modules/matomo/config config
ln -sf /disk/admin/modules/matomo/tmp tmp
[ -f $DIR/index.php ] || exit 1
