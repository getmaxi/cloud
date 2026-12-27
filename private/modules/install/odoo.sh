#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The nightly source archive of the 20.0 community edition (VERSION = 20.0.<date>) in a python 3.12 venv
apt-get -y install libpq-dev libldap2-dev libsasl2-dev libxml2-dev libxslt1-dev libjpeg-dev zlib1g-dev fonts-noto-cjk
FILE=odoo_${VERSION}.zip
cd /home/ai/build
WGET https://nightly.odoo.com/20.0/nightly/src/$FILE
rm -rf /home/ai/build/$MODULE $DIR
mkdir /home/ai/build/$MODULE
unzip -q $FILE -d /home/ai/build/$MODULE || exit 1
mv /home/ai/build/$MODULE/odoo-* $DIR
rm -rf /home/ai/build/$MODULE
"$PIPSH" -f $DIR/venv -v 3.12 -s
export PIP_CONFIG_FILE=/dev/null
$DIR/venv/bin/pip install wheel "setuptools<81" || exit 1
$DIR/venv/bin/pip install -r $DIR/requirements.txt || exit 1
$DIR/venv/bin/pip install --no-deps -e $DIR || exit 1
$DIR/venv/bin/odoo --version || exit 1
