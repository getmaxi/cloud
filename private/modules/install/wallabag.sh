#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=wallabag-${VERSION#v}.tar.gz
WGET https://github.com/wallabag/wallabag/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
tar -xzf $FILE -C $DIR --strip-components=1 || exit 1
cd $DIR
# var/ and data/ are writable on /disk
[ -d var ] && mv var var.bak
[ -d data ] && mv data data.bak
ln -sfn /disk/admin/modules/wallabag/var var
ln -sfn /disk/admin/modules/wallabag/data data
cp app/config/parameters.yml.dist app/config/parameters.yml.bak
ln -sfn /disk/admin/modules/wallabag/parameters.yml app/config/parameters.yml
[ -d vendor ] && [ -f web/app.php ] || exit 1
