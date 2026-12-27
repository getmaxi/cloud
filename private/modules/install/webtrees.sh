#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build/cache/clone/webtrees
composer -n install --no-dev
# The languages: else written at the first view, in a folder read-only for Apache2 (error 500)
php index.php compile-po-files > /dev/null || exit 1
[ -f resources/lang/fr/messages.php ] || exit 1
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git --exclude tests ./ $DIR/
cd $DIR
mv data data.bak
ln -sf /disk/admin/modules/webtrees/data
