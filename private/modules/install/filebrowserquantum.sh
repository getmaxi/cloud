#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=linux-arm64-filebrowser
WGET https://github.com/gtsteffaniak/filebrowser/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
install -m 755 $FILE $DIR/filebrowser || exit 1
$DIR/filebrowser version || exit 1
