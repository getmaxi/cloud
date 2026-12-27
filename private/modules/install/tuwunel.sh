#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=${VERSION}-release-default-aarch64-v8-linux-gnu-tuwunel.zst
WGET https://github.com/matrix-construct/tuwunel/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
zstd -d -f "$(readlink -f $FILE)" -o $DIR/tuwunel || exit 1
chmod 755 $DIR/tuwunel
$DIR/tuwunel --version || exit 1
