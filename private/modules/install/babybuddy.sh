#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=babybuddy-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/babybuddy/babybuddy/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
rm -rf $DIR
cp -a $B $DIR
"$PIPSH" -f $DIR/venv -v 3.12 -s
PIP_CONFIG_FILE=/dev/null $DIR/venv/bin/pip install -r $DIR/requirements.txt gunicorn || exit 1
rm -rf "${DIR:?}"/data "${DIR:?}"/media
ln -s /disk/admin/modules/babybuddy/data $DIR/data
ln -s /disk/admin/modules/babybuddy/media $DIR/media
[ -d $DIR/static ] || exit 1
