#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=yuvomi-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/ulsklyc/yuvomi/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
npm ci || exit 1
npm run build || exit 1
npm prune --omit=dev || exit 1
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
[ -d $DIR/node_modules/express ] || exit 1
