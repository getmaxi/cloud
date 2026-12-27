#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The desktop archive without electron: the kernel (http server) with its appearance, stage, guide and changelogs
cd /home/ai/build
FILE=siyuan-${VERSION#v}-linux-arm64.tar.gz
WGET https://github.com/siyuan-note/siyuan/releases/download/${VERSION}/$FILE
rm -rf $DIR /home/ai/build/$MODULE
mkdir -p $DIR /home/ai/build/$MODULE
tar -xzf $FILE -C /home/ai/build/$MODULE --strip-components=1 || exit 1
rsync -a --exclude app.asar --exclude app /home/ai/build/$MODULE/resources/ $DIR/
rm -rf /home/ai/build/$MODULE
[ -x $DIR/kernel/SiYuan-Kernel ] && [ -d $DIR/stage ] && [ -d $DIR/appearance ] || exit 1
