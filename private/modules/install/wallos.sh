#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

FILE=wallos-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/ellite/Wallos/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $DIR
mkdir $DIR
tar -xzf $FILE -C $DIR --strip-components=1 || exit 1
cd $DIR
mv db db.bak
ln -sfn /disk/admin/modules/wallos/db db
[ -d images/uploads ] && mv images/uploads images/uploads.bak
ln -sfn /disk/admin/modules/wallos/uploads images/uploads
[ -f index.php ] || exit 1
