#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=nodebb-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/NodeBB/NodeBB/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
cp install/package.json package.json
npm install --omit=dev || exit 1
# Its guard answers 503 to everybody above 100 ms of delay: always the case while it wakes on a Pi, and the page stays there
sed -i 's/"eventLoopCheckEnabled": 1/"eventLoopCheckEnabled": 0/' $B/install/data/defaults.json
grep -q '"eventLoopCheckEnabled": 0' $B/install/data/defaults.json || exit 1
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
ln -sfn /disk/admin/modules/nodebb/config.json $DIR/config.json
# Written by the setup and the forum: on /disk
mv $DIR/public/uploads $DIR/uploads.bak
rm -rf "${DIR:?}"/build "${DIR:?}"/logs
ln -s /disk/admin/modules/nodebb/uploads $DIR/public/uploads
ln -s /disk/admin/modules/nodebb/build $DIR/build
ln -s /disk/admin/modules/nodebb/logs $DIR/logs
# The emoji plugin builds its files next to itself
EMOJI=$DIR/node_modules/nodebb-plugin-emoji/build
sed -i "s#^exports.assetsDir = .*#exports.assetsDir = '/disk/admin/modules/nodebb/emoji';#" $EMOJI/lib/build.js
grep -q "modules/nodebb/emoji" $EMOJI/lib/build.js || exit 1
rm -rf "${EMOJI:?}"/emoji
ln -s /disk/admin/modules/nodebb/emoji $EMOJI/emoji
[ -d $DIR/node_modules/express ] || exit 1
