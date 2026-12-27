#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The Meteor bundle of the project for arm64
cd /home/ai/build
FILE=wekan-${VERSION#v}-arm64.zip
WGET https://github.com/wekan/wekan/releases/download/${VERSION}/$FILE
rm -rf $DIR /home/ai/build/$MODULE
mkdir -p /home/ai/build/$MODULE
unzip -q $FILE -d /home/ai/build/$MODULE || exit 1
mv /home/ai/build/$MODULE/bundle $DIR || exit 1
rm -rf /home/ai/build/$MODULE
[ -f $DIR/main.js ] || exit 1
