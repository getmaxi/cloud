#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

apt-get -y install jpegoptim optipng pngquant php-imagick
B=/home/ai/build/$MODULE
FILE=pixelfed-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/pixelfed/pixelfed/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
COMPOSER_ALLOW_SUPERUSER=1 composer install --no-dev --optimize-autoloader --no-interaction --ignore-platform-reqs --no-scripts || exit 1
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
cd $DIR
# .env, storage and bootstrap/cache are writable on /disk, seeded by the reset
mv storage storage.bak
mv bootstrap/cache bootstrap/cache.bak
ln -sf /disk/admin/modules/pixelfed/storage storage
ln -sfn /disk/admin/modules/pixelfed/storage/app/public public/storage
ln -sf /disk/admin/modules/pixelfed/bootstrapcache bootstrap/cache
ln -sf /disk/admin/modules/pixelfed/env .env
[ -f $DIR/vendor/autoload.php ] || exit 1
