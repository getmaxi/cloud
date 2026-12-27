#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=Leantime-${VERSION}.tar.gz
WGET https://github.com/Leantime/leantime/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
tar -xzf $FILE -C $DIR --strip-components=1 || exit 1
# Writable on /disk, seeded by the reset
mv $DIR/storage $DIR/storage.bak
mv $DIR/bootstrap/cache $DIR/bootstrap/cache.bak
ln -sfn /disk/admin/modules/leantime/storage $DIR/storage
ln -sfn /disk/admin/modules/leantime/bootstrapcache $DIR/bootstrap/cache
rm -rf "${DIR:?}"/userfiles "${DIR:?}"/public/userfiles
ln -sfn /disk/admin/modules/leantime/userfiles $DIR/userfiles
ln -sfn /disk/admin/modules/leantime/publicuserfiles $DIR/public/userfiles
ln -sfn /disk/admin/modules/leantime/env $DIR/config/.env
[ -f $DIR/public/index.php ] && [ -d $DIR/vendor ] || exit 1
