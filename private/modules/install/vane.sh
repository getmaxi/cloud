#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# Next.js standalone, as Dockerfile.slim (searxng of the searxng module)
B=/home/ai/build/$MODULE
FILE=vane-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/ItzCrazyKns/Vane/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export NEXT_TELEMETRY_DISABLED=1 NODE_OPTIONS=--max-old-space-size=4096
yarn install --frozen-lockfile --network-timeout 600000 || exit 1
mkdir -p data
yarn build || exit 1
rm -rf $DIR
cp -a .next/standalone $DIR
cp -a public drizzle $DIR/
mkdir -p $DIR/.next
cp -a .next/static $DIR/.next/
# Forgotten by the standalone build: the PDF files
cp -a node_modules/@napi-rs/canvas-linux-arm64-gnu $DIR/node_modules/@napi-rs/ || exit 1
rm -rf "${DIR:?}"/data "${DIR:?}"/uploads
ln -sfn /disk/admin/modules/vane/data $DIR/data
ln -sfn /disk/admin/modules/vane/uploads $DIR/uploads
[ -f $DIR/server.js ] || exit 1
