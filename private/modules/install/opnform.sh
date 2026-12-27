#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=opnform-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/OpnForm/OpnForm/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
cd $B/client
export NODE_OPTIONS=--max-old-space-size=6144
npm ci || npm install || exit 1
npm run build || exit 1
cd $B/api
COMPOSER_ALLOW_SUPERUSER=1 composer install --no-dev --optimize-autoloader --no-interaction --ignore-platform-reqs --no-scripts || exit 1
rm -rf $DIR
cp -a $B/api $DIR
cp -a $B/client/.output $DIR/client || exit 1
cd $DIR
# .env, storage and bootstrap/cache are writable on /disk, seeded by the reset
mv storage storage.bak
mv bootstrap/cache bootstrap/cache.bak
ln -sf /disk/admin/modules/opnform/storage storage
ln -sf /disk/admin/modules/opnform/bootstrapcache bootstrap/cache
ln -sf /disk/admin/modules/opnform/env .env
