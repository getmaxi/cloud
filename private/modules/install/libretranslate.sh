#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The translation models (argos) are downloaded at the first start in the home folder of the service
B=/home/ai/build/$MODULE
FILE=libretranslate-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/LibreTranslate/LibreTranslate/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
"$PIPSH" -f $DIR -v 3.11 -s
export PIP_CONFIG_FILE=/dev/null
$DIR/bin/pip install Babel==2.12.1 || exit 1
$DIR/bin/python scripts/compile_locales.py || exit 1
$DIR/bin/pip install torch --index-url https://download.pytorch.org/whl/cpu || exit 1
$DIR/bin/pip install "numpy<2" gunicorn . || exit 1
$DIR/bin/libretranslate --help > /dev/null || exit 1
