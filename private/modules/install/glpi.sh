#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=glpi-${VERSION}.tgz
WGET https://github.com/glpi-project/glpi/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
tar -xzf $FILE -C $DIR --strip-components=1 || exit 1
mv $DIR/config $DIR/config.bak
mv $DIR/files $DIR/files.bak
ln -sfn /disk/admin/modules/glpi/config $DIR/config
ln -sfn /disk/admin/modules/glpi/files $DIR/files
[ -f $DIR/public/index.php ] || exit 1
