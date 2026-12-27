#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=hievents-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/HiEventsDev/hi.events/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
cd $B/frontend
export NODE_OPTIONS=--max-old-space-size=4096
yarn install --frozen-lockfile || exit 1
yarn build || exit 1
cd $B/backend
COMPOSER_ALLOW_SUPERUSER=1 composer install --no-dev --optimize-autoloader --no-interaction --ignore-platform-reqs --no-scripts || exit 1
rm -rf $DIR
cp -a $B/backend $DIR
cp -a $B/frontend $DIR/frontend
cd $DIR
# .env, storage and bootstrap/cache are writable on /disk, seeded by the reset
mv storage storage.bak
mv bootstrap/cache bootstrap/cache.bak
ln -sf /disk/admin/modules/hievents/storage storage
ln -sf /disk/admin/modules/hievents/bootstrapcache bootstrap/cache
ln -sf /disk/admin/modules/hievents/env .env
[ -d $DIR/frontend/dist ] || exit 1
