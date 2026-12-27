#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=bookorbit-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/bookorbit/bookorbit/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export NODE_OPTIONS=--max-old-space-size=4096 CI=true npm_config_engine_strict=false
pnpm install --frozen-lockfile || exit 1
pnpm --filter @bookorbit/types run build || exit 1
pnpm --filter client run build-only || exit 1
pnpm --filter server run build || exit 1
rm -rf $DIR
pnpm --config.allow-unused-patches=true --filter server deploy --prod --legacy $DIR || exit 1
[ -d $DIR/dist ] || cp -a server/dist $DIR/dist
mkdir -p $DIR/migrations
cp -a server/src/db/migrations/. $DIR/migrations/
cp -a client/dist $DIR/public
"$PIPSH" -f $DIR/venv -s
PIP_CONFIG_FILE=/dev/null $DIR/venv/bin/pip install -r server/requirements/kobo-cloudscraper.txt || exit 1
[ -f $DIR/public/index.html ] || exit 1
