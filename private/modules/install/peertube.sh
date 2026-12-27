#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The release archive with its production dependencies
cd /home/ai/build
FILE=peertube-${VERSION}.tar.xz
WGET https://github.com/Chocobozzz/PeerTube/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
tar -xJf $FILE -C $DIR --strip-components=1 || exit 1
cd $DIR
NOCLIENT=1 pnpm install --prod --frozen-lockfile || npm run install-node-dependencies -- --production || exit 1
[ -f $DIR/dist/server.js ] && [ -d $DIR/node_modules ] || exit 1
