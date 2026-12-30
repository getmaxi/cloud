#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=blinko-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/blinkospace/blinko/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export NODE_OPTIONS=--max-old-space-size=4096
# The port is fixed, on all the addresses
sed -i -e 's/^const PORT = 1111;/const PORT = Number(process.env.PORT || 1111);/' -e 's/listen(PORT, "0.0.0.0"/listen(PORT, "127.0.0.1"/' server/index.ts
bun install || exit 1
bun run build:web || exit 1
bun run build:seed
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
# Editor files, looked for next to the server
cp -a $B/server/lute.min.js $B/server/vditor $DIR/dist/
# The web app is looked for in server/public
ln -sfn ../dist/public $DIR/server/public
# Its login page always from the server, not from the browser: the automatic login is added to it
sed -i 's#denylist:\[/^\\/api#denylist:[/^\\/signin/,/^\\/api#' $DIR/dist/public/sw.js
grep -q 'denylist:\[/^\\/signin/' $DIR/dist/public/sw.js || exit 1
[ -d $DIR/dist ] || exit 1
