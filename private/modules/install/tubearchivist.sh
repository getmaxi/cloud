#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# It needs elasticsearch and Redis; ffmpeg and deno of the system
B=/home/ai/build/$MODULE
FILE=tubearchivist-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/tubearchivist/tubearchivist/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
cd $B/frontend
npm install || exit 1
npm run build:deploy || exit 1
rm -rf $DIR
cp -a $B/backend $DIR
cp -a dist $DIR/static
"$PIPSH" -f $DIR/venv -v 3.14 -s
PIP_CONFIG_FILE=/dev/null $DIR/venv/bin/pip install -r $DIR/requirements.txt || exit 1
[ -f $DIR/static/index.html ] || exit 1
