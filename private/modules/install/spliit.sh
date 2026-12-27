#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=spliit-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/spliit-app/spliit/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export NEXT_TELEMETRY_DISABLED=1 NODE_OPTIONS=--max-old-space-size=4096
export POSTGRES_PRISMA_URL=postgresql://build:build@localhost:5432/build POSTGRES_URL_NON_POOLING=postgresql://build:build@localhost:5432/build
# The postinstall migrates a database
npm ci --ignore-scripts || exit 1
npx prisma generate || exit 1
npm run build || exit 1
rm -rf .next/cache
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
# The resized images
ln -s /disk/admin/modules/spliit/cache $DIR/.next/cache
[ -d $DIR/.next ] || exit 1
