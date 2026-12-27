#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=homebox_Linux_arm64.tar.gz
WGET https://github.com/sysadminsmedia/homebox/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
tar -xzf $FILE -C $DIR || exit 1
[ -x $DIR/homebox ] || exit 1
