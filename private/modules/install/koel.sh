#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=koel-${VERSION}.tar.gz
WGET https://github.com/koel/koel/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
tar -xzf $FILE -C $DIR --strip-components=1 || exit 1
cd $DIR
[ -d vendor ] || COMPOSER_ALLOW_SUPERUSER=1 composer install --no-dev --optimize-autoloader --no-interaction || exit 1
# .env, storage and bootstrap/cache are writable on /disk, seeded by the reset
mv storage storage.bak
mv bootstrap/cache bootstrap/cache.bak
ln -sf /disk/admin/modules/koel/storage storage
ln -sf /disk/admin/modules/koel/bootstrapcache bootstrap/cache
ln -sf /disk/admin/modules/koel/env .env
[ -f $DIR/artisan ] && [ -d $DIR/public/build ] || exit 1
