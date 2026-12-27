#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=termix-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/Termix-SSH/Termix/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export NODE_OPTIONS=--max-old-space-size=4096 ELECTRON_SKIP_BINARY_DOWNLOAD=1 HUSKY=0
npm ci || exit 1
npm run build || exit 1
npm run build:backend || exit 1
npm prune --omit=dev --ignore-scripts || exit 1
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
# Its page: the starting page while its server is hibernated
[ -d $DIR/dist/backend ] || exit 1
