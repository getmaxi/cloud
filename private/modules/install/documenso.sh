#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=documenso-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/documenso/documenso/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export NODE_OPTIONS=--max-old-space-size=6144 HUSKY=0 PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1
export NEXT_PRIVATE_ENCRYPTION_KEY=CAFEBABE NEXT_PRIVATE_ENCRYPTION_SECONDARY_KEY=DEADBEEF
npm ci || exit 1
npx turbo run build --filter=@documenso/remix... || exit 1
npm ci --omit=dev --no-audit --no-fund || exit 1
npx prisma generate --schema ./packages/prisma/schema.prisma --generator client || exit 1
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
# It listens on all the addresses
sed -i 's/serve({ fetch: handler.fetch, port })/serve({ fetch: handler.fetch, port, hostname: "127.0.0.1" })/' $DIR/apps/remix/build/server/main.js
grep -q '"127.0.0.1"' $DIR/apps/remix/build/server/main.js || exit 1
[ -d $DIR/apps/remix/build ] || exit 1
