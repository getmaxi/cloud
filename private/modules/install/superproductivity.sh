#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# Static web app (data in the browser, sync by WebDAV/Dropbox)
B=/home/ai/build/$MODULE
FILE=superproductivity-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/super-productivity/super-productivity/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export NODE_OPTIONS=--max-old-space-size=6144
npm ci --ignore-scripts || exit 1
npm run prepare || exit 1
touch .env
npm run env
npm run buildFrontend:prodWeb || exit 1
rm -rf $DIR
cp -a dist/browser $DIR
[ -f $DIR/index.html ] || exit 1
