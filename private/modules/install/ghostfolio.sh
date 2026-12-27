#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=ghostfolio-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/ghostfolio/ghostfolio/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export NODE_OPTIONS=--max-old-space-size=6144 NX_DAEMON=false
npm ci || exit 1
npm run build:production || exit 1
cp package-lock.json dist/apps/api/
cd dist/apps/api
npm ci || exit 1
# The prisma command, for the generate below and the migrations of the reset
npm install --no-save prisma@$(jq -r '.devDependencies.prisma // .dependencies.prisma' $B/package.json) || exit 1
cp -a $B/.config $B/prisma $B/package.json .
npm run database:generate-typings || exit 1
rm -rf $DIR
mkdir -p $DIR/apps
cp -a $B/dist/apps/api $DIR/apps/api
cp -a $B/dist/apps/client $DIR/apps/client
[ -f $DIR/apps/api/main.js ] && [ -d $DIR/apps/api/node_modules/.prisma/client ] || exit 1
