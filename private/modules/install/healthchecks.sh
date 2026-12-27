#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=healthchecks-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/healthchecks/healthchecks/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
rm -rf $DIR
cp -a $B $DIR
"$PIPSH" -f $DIR/venv -v 3.14 -s
export PIP_CONFIG_FILE=/dev/null
$DIR/venv/bin/pip install apprise gunicorn "psycopg[c]" -r $DIR/requirements.txt || exit 1
cd $DIR
DEBUG=False SECRET_KEY=build-key venv/bin/python manage.py collectstatic --noinput || exit 1
DEBUG=False SECRET_KEY=build-key venv/bin/python manage.py compress || exit 1
