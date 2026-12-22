#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The release archive: vendor and the built assets included. .env, storage and bootstrap/cache are in /disk/admin/modules/pnlcs,
# seeded by the reset (public/storage: the link of artisan storage:link)
FILE=pnlcs-${VERSION#v}.tar.gz
cd /home/ai/build
WGET https://github.com/Panelica/pnlcs/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
tar -xzf $FILE -C $DIR --strip-components=1 || exit 1
cd $DIR
[ -f public/build/manifest.json ] && [ -f vendor/autoload.php ] || exit 1
mv storage storage.bak
mv bootstrap/cache bootstrap/cache.bak
ln -sf /disk/admin/modules/pnlcs/storage storage
ln -sf /disk/admin/modules/pnlcs/bootstrapcache bootstrap/cache
ln -sf /disk/admin/modules/pnlcs/env .env
ln -sf /disk/admin/modules/pnlcs/storage/app/public public/storage
rm -rf node_modules .env.example .env.testing.example
