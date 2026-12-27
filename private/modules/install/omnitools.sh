#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=omnitools-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/iib0011/omni-tools/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
# The build shows the commit hash
git init -q && git add package.json && git -c user.name=maxi -c user.email=maxi@localhost commit -q -m ${VERSION} || exit 1
npm ci --ignore-scripts || exit 1
NODE_OPTIONS=--max-old-space-size=4096 npm run build || exit 1
rm -rf $DIR
cp -a dist $DIR
[ -f $DIR/index.html ] || exit 1
