#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# backend (django, uv, python 3.14) and web-frontend (nuxt)
apt-get -y install libpq-dev
B=/home/ai/build/$MODULE
FILE=baserow-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/baserow/baserow/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
cd /home/ai/build
WGET https://github.com/astral-sh/uv/releases/download/0.13.4/uv-aarch64-unknown-linux-gnu.tar.gz uv-0.13.4-aarch64.tar.gz
mkdir -p /home/ai/build/cache/bin
tar -xzf uv-0.13.4-aarch64.tar.gz -C /home/ai/build/cache/bin --strip-components=1
export PATH=/home/ai/build/cache/bin:$PATH UV_CACHE_DIR=/home/ai/build/cache/uv UV_LINK_MODE=copy UV_PYTHON_DOWNLOADS=0
cd $B/web-frontend
yarn install --frozen-lockfile || exit 1
yarn build || exit 1
rm -rf node_modules
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
cd $DIR/backend
uv sync --frozen --no-dev --python /usr/local/bin/python3.14 || exit 1
[ -f $DIR/web-frontend/.output/server/index.mjs ] || exit 1
