#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

FILE=invoiceshelf-${VERSION}.zip
cd /home/ai/build
WGET https://github.com/InvoiceShelf/InvoiceShelf/releases/download/${VERSION}/InvoiceShelf.zip $FILE
rm -rf $DIR /home/ai/build/$MODULE
mkdir -p /home/ai/build/$MODULE
unzip -q $FILE -d /home/ai/build/$MODULE || exit 1
mv /home/ai/build/$MODULE/InvoiceShelf $DIR || exit 1
rm -rf /home/ai/build/$MODULE
cd $DIR
# .env, storage and bootstrap/cache are writable on /disk, seeded by the reset
mv storage storage.bak
mv bootstrap/cache bootstrap/cache.bak
ln -sf /disk/admin/modules/invoiceshelf/storage storage
ln -sfn /disk/admin/modules/invoiceshelf/storage/app/public public/storage
ln -sf /disk/admin/modules/invoiceshelf/bootstrapcache bootstrap/cache
ln -sf /disk/admin/modules/invoiceshelf/env .env
[ -f $DIR/artisan ] || exit 1
