#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=${VERSION}.zip
WGET https://github.com/mautic/mautic/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
unzip -q -o $FILE -d $DIR || exit 1
# It asks for MySQL 8.4, the box has 8.0
sed -i 's/"minimum_mysql_version": "8.4.0"/"minimum_mysql_version": "8.0.0"/' $DIR/app/release_metadata.json
# Writable on /disk, seeded by the reset
for F in config var media translations; do
	mv $DIR/$F $DIR/$F.bak
	ln -sfn /disk/admin/modules/mautic/$F $DIR/$F
done
[ -f $DIR/index.php ] && [ -d $DIR/vendor ] || exit 1
