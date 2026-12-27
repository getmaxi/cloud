#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The release archive (built frontend) with the dependencies of its backend. data/ and config.yml are on /disk
cd /home/ai/build
FILE=wiki-js.tar.gz
WGET https://github.com/requarks/wiki/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
tar -xzf $FILE -C $DIR || exit 1
cd $DIR/backend
npm_config_engine_strict=false PUPPETEER_SKIP_DOWNLOAD=true npm ci --omit=dev || exit 1
cd $DIR
rm -rf data
ln -sfn /disk/admin/modules/wikijs/data data
ln -sfn /disk/admin/modules/wikijs/config.yml config.yml
# It wants node 26, the box has 24: its own copy
NODE=v26.15.1
FILE=node-${NODE}-linux-arm64.tar.xz
cd /home/ai/build
WGET https://nodejs.org/dist/${NODE}/$FILE
mkdir -p $DIR/node
tar -xJf $FILE -C $DIR/node --strip-components=1 || exit 1
