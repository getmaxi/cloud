#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=libredesk_${VERSION#v}_linux_arm64.tar.gz
WGET https://github.com/abhinavxd/libredesk/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
tar -xzf $FILE -C $DIR || exit 1
$DIR/libredesk --version || exit 1
