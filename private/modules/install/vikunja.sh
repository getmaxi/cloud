#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=vikunja-${VERSION}-linux-arm64-full.zip
WGET https://github.com/go-vikunja/vikunja/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
unzip -q -o $FILE -d $DIR || exit 1
mv $DIR/vikunja-*-arm64 $DIR/vikunja
chmod 755 $DIR/vikunja
$DIR/vikunja version || exit 1
