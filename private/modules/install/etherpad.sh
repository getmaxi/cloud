#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=etherpad-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/ether/etherpad/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export CI=true npm_config_engine_strict=false
pnpm install --frozen-lockfile || exit 1
pnpm run build:etherpad || exit 1
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
ln -sfn /disk/admin/modules/etherpad/settings.json $DIR/settings.json
rm -rf "${DIR:?}"/var "${DIR:?}"/src/plugin_packages
ln -s /disk/admin/modules/etherpad/var $DIR/var
ln -s /disk/admin/modules/etherpad/plugin_packages $DIR/src/plugin_packages
[ -d $DIR/src/node ] || exit 1
