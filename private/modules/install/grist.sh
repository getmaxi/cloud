#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The formulas run in pyodide (no gVisor sandbox): sandbox/pyodide of the project
B=/home/ai/build/$MODULE
FILE=grist-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/gristlabs/grist-core/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export NODE_OPTIONS=--max-old-space-size=4096
yarn install --frozen-lockfile --network-timeout 600000 || exit 1
yarn run build:prod || exit 1
(cd sandbox/pyodide && make setup) || exit 1
yarn install --prod --frozen-lockfile --network-timeout 600000 || exit 1
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
"$PIPSH" -f $DIR/venv -v 3.11 -s
PIP_CONFIG_FILE=/dev/null $DIR/venv/bin/pip install -r $DIR/sandbox/requirements.txt || exit 1
[ -d $DIR/_build ] && [ -d $DIR/static ] || exit 1
