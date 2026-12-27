#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=solidtime-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/solidtime-io/solidtime/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
COMPOSER_ALLOW_SUPERUSER=1 composer install --no-dev --optimize-autoloader --no-interaction --ignore-platform-reqs --no-scripts || exit 1
npm ci || exit 1
NODE_OPTIONS=--max-old-space-size=4096 npm run build || exit 1
rm -rf node_modules
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
cd $DIR
# .env, storage and bootstrap/cache are writable on /disk, seeded by the reset
mv storage storage.bak
mv bootstrap/cache bootstrap/cache.bak
ln -sf /disk/admin/modules/solidtime/storage storage
ln -sfn /disk/admin/modules/solidtime/storage/app/public public/storage
ln -sf /disk/admin/modules/solidtime/bootstrapcache bootstrap/cache
ln -sf /disk/admin/modules/solidtime/env .env
[ -d $DIR/public/build ] || exit 1
