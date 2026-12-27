#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=chartdb-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/chartdb/chartdb/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
printf 'VITE_HIDE_CHARTDB_CLOUD=true\nVITE_DISABLE_ANALYTICS=true\n' > .env
npm ci || exit 1
NODE_OPTIONS=--max-old-space-size=4096 npm run build || exit 1
rm -rf $DIR
cp -a dist $DIR
[ -f $DIR/index.html ] || exit 1
