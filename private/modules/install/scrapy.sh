#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# Command-line framework: a venv in $DIR (lxml, cryptography and twisted have aarch64 wheels), the command linked in /usr/local/bin
cd /home/ai/build
"$PIPSH" -f $DIR -s || exit 1
$DIR/bin/pip install --no-cache-dir "scrapy==${VERSION}" || exit 1
ln -sf $DIR/bin/scrapy /usr/local/bin/scrapy
$DIR/bin/scrapy version | grep -q "^Scrapy ${VERSION}" || exit 1
