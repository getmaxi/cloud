#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=pocket-id_linux_arm64
WGET https://github.com/pocket-id/pocket-id/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
install -m 755 $FILE $DIR/pocket-id || exit 1
$DIR/pocket-id version || exit 1
