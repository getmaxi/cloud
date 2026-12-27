#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# It needs MongoDB and Redis
PNPM="npx -y pnpm@9.15.9"
B=/home/ai/build/$MODULE
FILE=heyform-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/heyform/heyform/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export NODE_OPTIONS=--max-old-space-size=4096 CI=true
$PNPM install --frozen-lockfile || exit 1
# As its Dockerfile: the page of the server, with its configuration inside
cp packages/server/view/index.html packages/webapp/index.html || exit 1
$PNPM build:shared || exit 1
$PNPM --filter ./packages/server build || exit 1
$PNPM --filter ./packages/webapp build || exit 1
mkdir -p packages/server/static/upload packages/server/view
cp -R packages/webapp/dist/static/. packages/server/static/ || exit 1
cp packages/webapp/dist/index.html packages/server/view/index.html
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
[ -d $DIR/packages/server/dist ] || exit 1
