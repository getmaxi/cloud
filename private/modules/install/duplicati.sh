#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=duplicati-${VERSION#v}-linux-arm64-cli.zip
WGET https://github.com/duplicati/duplicati/releases/download/${VERSION}/$FILE
rm -rf $DIR /home/ai/build/$MODULE
mkdir -p /home/ai/build/$MODULE
unzip -q $FILE -d /home/ai/build/$MODULE || exit 1
mv /home/ai/build/$MODULE/duplicati-* $DIR || exit 1
rm -rf /home/ai/build/$MODULE
[ -f $DIR/duplicati-server ] || exit 1
