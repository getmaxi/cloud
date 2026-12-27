#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

FILE=dolibarr-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/Dolibarr/dolibarr/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $DIR
mkdir $DIR
tar -xzf $FILE -C $DIR --strip-components=1 || exit 1
cd $DIR
ln -sfn /disk/admin/modules/dolibarr/conf.php htdocs/conf/conf.php
[ -f htdocs/index.php ] || exit 1
