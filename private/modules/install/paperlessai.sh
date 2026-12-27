#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=paperlessai-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/clusterzx/paperless-ai/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1
npm ci --no-audit --no-fund || exit 1
npm run build || exit 1
npm prune --omit=dev --no-audit --no-fund || exit 1
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
ln -sfn /disk/admin/modules/paperlessai/data $DIR/data
[ -d $DIR/dist ] || exit 1
