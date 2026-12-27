#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=openarchiver-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/LogicLabs-OU/OpenArchiver/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
sed -i "s/app.listen(PORT_BACKEND, /app.listen(Number(PORT_BACKEND), '127.0.0.1', /" apps/open-archiver/index.ts
export NODE_OPTIONS=--max-old-space-size=4096 CI=true
pnpm install --frozen-lockfile || exit 1
pnpm run build:oss || exit 1
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
[ -f $DIR/apps/open-archiver/dist/index.js ] || exit 1
