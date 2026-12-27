#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=kavita-linux-arm64.tar.gz
WGET https://github.com/Kareadita/Kavita/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
tar -xzf $FILE -C $DIR --strip-components=1 || exit 1
chmod 755 $DIR/Kavita
rm -rf "${DIR:?}"/config
ln -sfn /disk/admin/modules/kavita/config $DIR/config
[ -x $DIR/Kavita ] || exit 1
