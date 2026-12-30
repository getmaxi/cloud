#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=trek-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/liketrek/TREK/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
npm ci --workspace=shared && npm run build --workspace=shared || exit 1
npm ci --workspace=client || exit 1
npm run build --workspace=client || exit 1
mv client/dist client.dist
npm ci --workspace=server --ignore-scripts || exit 1
node server/scripts/build-atlas-mesh.mjs || exit 1
npm run build --workspace=server || exit 1
rm -rf node_modules client
npm ci --workspace=server --omit=dev || exit 1
rm -rf server/public
mv client.dist server/public
# Its login page always from the server, not from the browser: the automatic login is added to it
sed -i 's#denylist:\[/^\\/api/#denylist:[/^\\/login/,/^\\/api/#' server/public/sw.js
grep -q 'denylist:\[/^\\/login/' server/public/sw.js || exit 1
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
ln -sfn /disk/admin/modules/trek/data $DIR/server/data
ln -sfn /disk/admin/modules/trek/uploads $DIR/server/uploads
[ -d $DIR/server/dist ] && [ -f $DIR/server/public/index.html ] || exit 1
