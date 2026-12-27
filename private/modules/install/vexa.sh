#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The meeting bots run in containers of their own: only the core services
B=/home/ai/build/$MODULE
FILE=vexa-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/Vexa-ai/vexa/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export NODE_OPTIONS=--max-old-space-size=4096 CI=true
pnpm install --frozen-lockfile || exit 1
pnpm run build || exit 1
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
