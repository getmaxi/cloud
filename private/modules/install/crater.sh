#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The last commit of the repository (its built assets in public/build, no node build). Its composer.lock pins packages for
# PHP < 8.2: composer update within the constraints of composer.json (Laravel 8.83, deprecations only on PHP 8.4)
cd /home/ai/build/cache/clone/crater
rm -rf $DIR
mkdir -p $DIR
cp -a app artisan bootstrap composer.json composer.lock config database LICENSE public resources routes server.php storage $DIR/
cd $DIR
[ -f public/build/manifest.json ] || exit 1
# A dev package listed in the providers (not installed without --dev)
sed -i "/Barryvdh\\\\LaravelIdeHelper\\\\IdeHelperServiceProvider::class,/d" config/app.php
composer update --no-dev --no-interaction --optimize-autoloader || exit 1
[ -f vendor/autoload.php ] || exit 1
# .env, storage and bootstrap/cache in /disk/admin/modules/crater, seeded by the reset (public/storage: artisan storage:link)
mv storage storage.bak
mv bootstrap/cache bootstrap/cache.bak
ln -sf /disk/admin/modules/crater/storage storage
ln -sf /disk/admin/modules/crater/bootstrapcache bootstrap/cache
ln -sf /disk/admin/modules/crater/env .env
ln -sf /disk/admin/modules/crater/storage/app/public public/storage
