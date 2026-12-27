#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=docmost-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/docmost/docmost/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export NX_DAEMON=false NODE_OPTIONS=--max-old-space-size=4096 CI=true npm_config_engine_strict=false
pnpm install --frozen-lockfile || exit 1
pnpm build || exit 1
# As the installer stage: the dist of each package and the production dependencies
rm -rf $DIR
mkdir -p $DIR
for P in apps/server apps/client packages/editor-ext packages/base-formula; do
	mkdir -p $DIR/$P
	cp -a $P/dist $P/package.json $DIR/$P/ || exit 1
done
cp -a package.json pnpm-lock.yaml pnpm-workspace.yaml patches $DIR/
cd $DIR
pnpm install --frozen-lockfile --prod --filter '!./apps/client' || exit 1
mkdir -p data
ln -sfn /disk/admin/modules/docmost/storage data/storage
# Written at the start with the settings of the box: on /disk, filled by the reset
mv $DIR/apps/client/dist/index.html $DIR/apps/client/dist/index.orig.html
for F in index.html index-template.html; do
	ln -sfn /disk/admin/modules/docmost/web/$F $DIR/apps/client/dist/$F
done
[ -f $DIR/apps/server/dist/main.js ] || exit 1
