#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

apt-get -y install ghostscript graphicsmagick libwebp-dev
B=/home/ai/build/$MODULE
FILE=taxhacker-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/vas3k/TaxHacker/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export NEXT_TELEMETRY_DISABLED=1 NODE_OPTIONS=--max-old-space-size=4096 DATABASE_URL=postgresql://build:build@localhost:5432/build
npm ci || exit 1
npx prisma generate || exit 1
npm run build || exit 1
rm -rf .next/cache
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
[ -d $DIR/.next ] || exit 1
