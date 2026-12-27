#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=wger-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/wger-project/wger/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
cd /home/ai/build
WGET https://github.com/astral-sh/uv/releases/download/0.13.4/uv-aarch64-unknown-linux-gnu.tar.gz uv-0.13.4-aarch64.tar.gz
mkdir -p /home/ai/build/cache/bin
tar -xzf uv-0.13.4-aarch64.tar.gz -C /home/ai/build/cache/bin --strip-components=1
export PATH=/home/ai/build/cache/bin:$PATH UV_CACHE_DIR=/home/ai/build/cache/uv UV_LINK_MODE=copy UV_PYTHON_DOWNLOADS=0
cd $B
npm ci || exit 1
npm install --no-save sass || exit 1
npm run build:css:sass || exit 1
rm -rf $DIR
cp -a $B $DIR
cd $DIR
uv sync --frozen --no-dev --group docker --python /usr/bin/python3 || exit 1
[ -f $DIR/wger/core/static/bootstrap-compiled.css ] || exit 1
# Its static files, all the node modules except the ones of the build only
DJANGO_SETTINGS_MODULE=settings.main PYTHONPATH=$DIR SECRET_KEY=build DJANGO_DEBUG=False DJANGO_DB_ENGINE=django.db.backends.sqlite3 DJANGO_DB_DATABASE=:memory: DJANGO_STATIC_ROOT=$DIR/static.root .venv/bin/python manage.py collectstatic --no-input --verbosity 0 \
	-i @mui -i typescript -i @rolldown -i "lightningcss*" -i es-toolkit -i recharts || exit 1
[ -f $DIR/static.root/staticfiles.json ] || exit 1
