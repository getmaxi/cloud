#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

apt-get -y install libpq-dev libwebp-dev libsasl2-dev libldap2-dev
B=/home/ai/build/$MODULE
FILE=mealie-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/mealie-recipes/mealie/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
cd /home/ai/build
WGET https://github.com/astral-sh/uv/releases/download/0.13.4/uv-aarch64-unknown-linux-gnu.tar.gz uv-0.13.4-aarch64.tar.gz
mkdir -p /home/ai/build/cache/bin
tar -xzf uv-0.13.4-aarch64.tar.gz -C /home/ai/build/cache/bin --strip-components=1
export PATH=/home/ai/build/cache/bin:$PATH UV_CACHE_DIR=/home/ai/build/cache/uv UV_LINK_MODE=copy UV_PYTHON_DOWNLOADS=0
cd $B/frontend
pnpm install --frozen-lockfile || exit 1
NODE_OPTIONS=--max-old-space-size=4096 pnpm generate || exit 1
rm -rf $B/mealie/frontend
cp -aL dist $B/mealie/frontend
cd $B
"$PIPSH" -f $DIR -v 3.14 -s
uv export --frozen --no-dev --no-emit-project --extra pgsql --format requirements-txt --output-file req.txt || exit 1
export PIP_CONFIG_FILE=/dev/null
$DIR/bin/pip install -r req.txt || exit 1
uv build --wheel --out-dir dist --python $DIR/bin/python || exit 1
$DIR/bin/pip install --no-deps dist/*.whl || exit 1
[ -x $DIR/bin/mealie ] || exit 1
