#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The api (django, uv) and the web app (angular) of another repository, served by the api from dist/
apt-get -y install libpq-dev
FILE=glitchtip-${VERSION}.tar.gz
B=/home/ai/build/$MODULE
cd /home/ai/build
WGET https://gitlab.com/glitchtip/glitchtip-backend/-/archive/${VERSION}/glitchtip-backend-${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd /home/ai/build
WGET https://github.com/astral-sh/uv/releases/download/0.13.4/uv-aarch64-unknown-linux-gnu.tar.gz uv-0.13.4-aarch64.tar.gz
mkdir -p /home/ai/build/cache/bin
tar -xzf uv-0.13.4-aarch64.tar.gz -C /home/ai/build/cache/bin --strip-components=1
export PATH=/home/ai/build/cache/bin:$PATH UV_CACHE_DIR=/home/ai/build/cache/uv UV_LINK_MODE=copy UV_PYTHON_DOWNLOADS=0
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
cd $DIR
uv sync --frozen --no-dev --python /usr/bin/python3 || exit 1
FILE=glitchtip-frontend-${VERSION}.tar.gz
cd /home/ai/build
WGET https://gitlab.com/glitchtip/glitchtip-frontend/-/archive/${VERSION}/$FILE $FILE
rm -rf $B-frontend
mkdir $B-frontend
tar -xzf $FILE -C $B-frontend --strip-components=1 || exit 1
cd $B-frontend
export NODE_OPTIONS=--max-old-space-size=4096 NG_CLI_ANALYTICS=false CYPRESS_INSTALL_BINARY=0
npm ci --no-audit --no-fund || exit 1
npm run build-prod || exit 1
cp -a dist/glitchtip-frontend/browser $DIR/dist || exit 1
cd $DIR
SECRET_KEY=build .venv/bin/python manage.py collectstatic --noinput || exit 1
# Uploads on /disk
rm -rf uploads
ln -s /disk/admin/modules/glitchtip/uploads uploads
[ -x $DIR/.venv/bin/python ] && [ -f $DIR/dist/index.html ] || exit 1
