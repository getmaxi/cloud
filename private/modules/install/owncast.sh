#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=owncast-${VERSION#v}-linux-arm64.zip
WGET https://github.com/owncast/owncast/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
unzip -q -o $FILE -d $DIR || exit 1
chmod 755 $DIR/owncast
ln -sfn /disk/admin/modules/owncast/data $DIR/data
[ -x $DIR/owncast ] || exit 1
