#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The django api (python 3.14), the web app (Next.js export) and the collaboration server (yjs)
apt-get -y install pandoc libpango-1.0-0 gettext
B=/home/ai/build/$MODULE
FILE=docs-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/suitenumerique/docs/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
cd /home/ai/build
WGET https://github.com/astral-sh/uv/releases/download/0.13.4/uv-aarch64-unknown-linux-gnu.tar.gz uv-0.13.4-aarch64.tar.gz
mkdir -p /home/ai/build/cache/bin
tar -xzf uv-0.13.4-aarch64.tar.gz -C /home/ai/build/cache/bin --strip-components=1
export PATH=/home/ai/build/cache/bin:$PATH UV_CACHE_DIR=/home/ai/build/cache/uv UV_LINK_MODE=copy UV_PYTHON_DOWNLOADS=0
cd $B/src/mail
yarn install --frozen-lockfile --ignore-engines && yarn build || exit 1
cd $B/src/frontend
yarn install --frozen-lockfile --ignore-engines || exit 1
(cd apps/impress && NODE_OPTIONS=--max-old-space-size=4096 yarn build) || exit 1
(cd $B/src/yhub-server && yarn install --frozen-lockfile --ignore-engines && yarn build) || exit 1
rm -rf $DIR
mkdir -p $DIR
cp -a $B/src/backend $DIR/backend
cp -a $B/src/yhub-server $DIR/yhub-server
cp -a $B/src/frontend/apps/impress/out $DIR/web
cd $DIR/backend
uv sync --frozen --no-dev --python /usr/local/bin/python3.14 || exit 1
[ -f $DIR/web/index.html ] || exit 1
