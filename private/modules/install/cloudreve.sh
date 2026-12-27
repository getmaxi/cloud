#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=cloudreve_${VERSION}_linux_arm64.tar.gz
WGET https://github.com/cloudreve/cloudreve/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
tar -xzf $FILE -C $DIR || exit 1
chmod 755 $DIR/cloudreve
$DIR/cloudreve --version || [ -x $DIR/cloudreve ] || exit 1
# Made by the version command, with its keys: nothing of it on the image
rm -rf "${DIR:?}"/data
