#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=kanboard-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/kanboard/kanboard/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
# vendor is part of the sources, no composer
[ -d data ] && mv data data.bak
rm -rf tests
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
ln -sfn /disk/admin/modules/kanboard/data $DIR/data
ln -sfn /disk/admin/modules/kanboard/config.php $DIR/config.php
[ -f $DIR/vendor/autoload.php ] || exit 1
