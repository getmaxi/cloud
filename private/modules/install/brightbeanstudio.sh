#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=brightbeanstudio-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/brightbeanxyz/brightbean-studio/archive/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
rm -rf $DIR
cp -a $B $DIR
"$PIPSH" -f $DIR/venv -v 3.12 -s
PIP_CONFIG_FILE=/dev/null $DIR/venv/bin/pip install -r $DIR/requirements.txt || exit 1
cd $DIR/theme/static_src
npm ci && npm run build || exit 1
rm -rf node_modules
cd $DIR
mkdir -p /home/ai/build/tmp
DJANGO_SETTINGS_MODULE=config.settings.production SECRET_KEY=build-placeholder DATABASE_URL=sqlite:////home/ai/build/tmp/brightbeanstudio.db \
	venv/bin/python manage.py collectstatic --noinput || exit 1
