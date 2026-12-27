#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=freescout-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/freescout-help-desk/freescout/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
COMPOSER_ALLOW_SUPERUSER=1 composer install --no-dev --no-autoloader --no-interaction --ignore-platform-reqs --no-scripts || exit 1
# This old package declares a folder that it doesn't have, an error for the composer of today
mkdir -p vendor/rap2hpoutre/laravel-log-viewer/src/controllers
COMPOSER_ALLOW_SUPERUSER=1 composer dump-autoload --no-dev --optimize --ignore-platform-reqs --no-scripts || exit 1
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
cd $DIR
# .env, storage and bootstrap/cache are writable on /disk, seeded by the reset
mv storage storage.bak
mv bootstrap/cache bootstrap/cache.bak
ln -sf /disk/admin/modules/freescout/storage storage
ln -sfn /disk/admin/modules/freescout/storage/app/public public/storage
ln -sf /disk/admin/modules/freescout/bootstrapcache bootstrap/cache
ln -sf /disk/admin/modules/freescout/env .env
# Also written by the web app: its script and style bundles, the added modules
for I in js css; do
	mv public/$I/builds public/$I/builds.bak
	ln -s /disk/admin/modules/freescout/builds/$I public/$I/builds
done
rm -rf Modules public/modules
ln -s /disk/admin/modules/freescout/modules Modules
ln -s /disk/admin/modules/freescout/publicmodules public/modules
[ -f $DIR/vendor/autoload.php ] || exit 1
