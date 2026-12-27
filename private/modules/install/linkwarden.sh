#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# web (Next.js) and worker of the yarn workspace, monolith (cargo) for the html archives, chromium of apt for playwright
MONOLITH=2.11.7
apt-get -y install chromium build-essential pkg-config libssl-dev
export RUSTUP_HOME=/home/ai/build/cache/rustup CARGO_HOME=/home/ai/build/cache/cargo
# 2 jobs: the rust release builds exhausted the 8G of the Pi5 otherwise
export CARGO_BUILD_JOBS=2
if [ ! -x $CARGO_HOME/bin/rustup ]; then
	curl -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal --default-toolchain none --no-modify-path || exit 1
fi
export PATH=$CARGO_HOME/bin:$PATH
rustup toolchain install stable --profile minimal || exit 1
B=/home/ai/build/$MODULE
FILE=linkwarden-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/linkwarden/linkwarden/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
corepack enable
export PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1 PRISMA_HIDE_UPDATE_MESSAGE=1 YARN_HTTP_TIMEOUT=10000000 NEXT_TELEMETRY_DISABLED=1
export NODE_OPTIONS=--max-old-space-size=4096
yarn workspaces focus linkwarden @linkwarden/web @linkwarden/worker || exit 1
yarn prisma:generate || exit 1
yarn web:build || exit 1
yarn workspaces focus --production linkwarden @linkwarden/web @linkwarden/worker || exit 1
rm -rf apps/web/.next/cache apps/mobile
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
# The resized images
ln -s /disk/admin/modules/linkwarden/cache $DIR/apps/web/.next/cache
cargo +stable install --locked monolith@${MONOLITH} --root $DIR/monolith || exit 1
[ -d $DIR/apps/web/.next ] && [ -x $DIR/monolith/bin/monolith ] || exit 1
