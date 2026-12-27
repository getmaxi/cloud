#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

FILE=forgejo-${VERSION#v}-linux-arm64
cd /home/ai/build
WGET https://codeberg.org/forgejo/forgejo/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
install -m 755 $FILE $DIR/forgejo || exit 1
$DIR/forgejo --version || exit 1
