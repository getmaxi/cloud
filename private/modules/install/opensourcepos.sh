#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The name of the archive has the commit of the version
FILE=opensourcepos.${VERSION}.8cf716.zip
cd /home/ai/build
WGET https://github.com/opensourcepos/opensourcepos/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
unzip -q -o $FILE -d $DIR || exit 1
# The command line of CodeIgniter, not in the archive
cp $DIR/vendor/codeigniter4/framework/spark $DIR/spark
# Writable on /disk, seeded by the reset
mv $DIR/writable $DIR/writable.bak
ln -sfn /disk/admin/modules/opensourcepos/writable $DIR/writable
[ -d $DIR/public/uploads ] && mv $DIR/public/uploads $DIR/public/uploads.bak
ln -sfn /disk/admin/modules/opensourcepos/uploads $DIR/public/uploads
ln -sfn /disk/admin/modules/opensourcepos/env $DIR/.env
[ -f $DIR/public/index.php ] || exit 1
