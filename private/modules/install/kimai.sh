#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=kimai-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/kimai/kimai/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
APP_ENV=prod COMPOSER_ALLOW_SUPERUSER=1 composer install --no-dev --optimize-autoloader --no-interaction --no-scripts || exit 1
# The styles and scripts of its bundles, a script of composer. Without serverVersion, it connects to the database to read it
APP_ENV=prod DATABASE_URL="mysql://build:build@127.0.0.1/build?charset=utf8mb4&serverVersion=8.0.46" php bin/console assets:install public || exit 1
[ -f public/bundles/tabler/tabler.css ] || exit 1
# var/ is writable on /disk
[ -d var ] && mv var var.bak
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
ln -sfn /disk/admin/modules/kimai/var $DIR/var
ln -sfn /disk/admin/modules/kimai/env.local $DIR/.env.local
[ -d $DIR/public/build ] && [ -f $DIR/vendor/autoload.php ] || exit 1
