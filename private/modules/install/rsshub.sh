#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# chromium of apt for the routes with a browser (CHROMIUM_EXECUTABLE_PATH). The routes use Temporal: node 26 in $DIR/node,
# also to run it
NODE=v26.15.1
apt-get -y install chromium
B=/home/ai/build/$MODULE
FILE=rsshub-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/DIYgod/RSSHub/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
FILE=node-${NODE}-linux-arm64.tar.xz
cd /home/ai/build
WGET https://nodejs.org/dist/${NODE}/$FILE
mkdir $B/node
tar -xJf $FILE -C $B/node --strip-components=1 || exit 1
cd $B
export PATH=$B/node/bin:$PATH
export PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=true PUPPETEER_SKIP_DOWNLOAD=true NODE_OPTIONS=--max-old-space-size=4096
pnpm install --frozen-lockfile || exit 1
pnpm build || exit 1
CI=true pnpm prune --prod --ignore-scripts || exit 1
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
[ -d $DIR/dist ] && [ -x $DIR/node/bin/node ] || exit 1
