#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The tag (its built themes in public/themes and public/build, no node build) and its PHP dependencies
FILE=bagisto-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/bagisto/bagisto/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $DIR
mkdir -p $DIR
tar -xzf $FILE -C $DIR --strip-components=1 || exit 1
cd $DIR
[ -f public/themes/shop/default/build/manifest.json ] || [ -d public/themes/shop/default ] || exit 1
composer install --no-dev --no-interaction --optimize-autoloader || exit 1
[ -f vendor/autoload.php ] || exit 1
# The installer posts the URL, the admin's name and email to updates.bagisto.com: not sent
sed -i -e "s|^        \$this->track();|        // No tracking (install of the maxi.cloud image)|" packages/Webkul/Installer/src/Listeners/Installer.php
grep -q "No tracking" packages/Webkul/Installer/src/Listeners/Installer.php || exit 1
rm -rf .github docker docker-compose.yml tests AGENTS.md CLAUDE.md phpunit.xml pint.json
# .env, storage and bootstrap/cache in /disk/admin/modules/bagisto, seeded by the reset (public/storage: artisan storage:link)
mv storage storage.bak
mv bootstrap/cache bootstrap/cache.bak
ln -sf /disk/admin/modules/bagisto/storage storage
ln -sf /disk/admin/modules/bagisto/bootstrapcache bootstrap/cache
ln -sf /disk/admin/modules/bagisto/env .env
ln -sf /disk/admin/modules/bagisto/storage/app/public public/storage
