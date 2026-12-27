#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# As the Dockerfile: the svelte frontend embedded in the rust server (deno_core/v8: hours of build on the Pi5), no nsjail.
# python (uv), bun, deno, go of the system run the scripts
apt-get -y install build-essential cmake clang mold pkg-config libssl-dev libclang-dev libxml2-dev libxmlsec1-dev libkrb5-dev libsasl2-dev
B=/home/ai/build/$MODULE
FILE=windmill-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/windmill-labs/windmill/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export RUSTUP_HOME=/home/ai/build/cache/rustup CARGO_HOME=/home/ai/build/cache/cargo
# 2 jobs: the rust release builds exhausted the 8G of the Pi5 otherwise
export CARGO_BUILD_JOBS=2
if [ ! -x $CARGO_HOME/bin/rustup ]; then
	curl -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal --default-toolchain none --no-modify-path || exit 1
fi
export PATH=$CARGO_HOME/bin:$PATH
(cd backend/windmill-api && . ./build_openapi.sh) || exit 1
cd $B/frontend
npm ci || exit 1
npm run generate-backend-client || exit 1
NODE_OPTIONS=--max-old-space-size=8192 npm run build || exit 1
cd $B/backend
rustup toolchain install "$(sed -n 's/channel = "\(.*\)"/\1/p' rust-toolchain.toml 2> /dev/null | grep . || echo 1.97.0)" --profile minimal || exit 1
SQLX_OFFLINE=true CARGO_NET_GIT_FETCH_WITH_CLI=true cargo build --release --features "static_frontend,all_languages,deno_core,quickjs,http_trigger,websocket,smtp,static_frontend,mcp" || exit 1
rm -rf $DIR
mkdir -p $DIR/bin
strip -o $DIR/bin/windmill target/release/windmill || exit 1
# For its Python scripts
cd /home/ai/build
WGET https://github.com/astral-sh/uv/releases/download/0.13.4/uv-aarch64-unknown-linux-gnu.tar.gz uv-0.13.4-aarch64.tar.gz
tar -xzf uv-0.13.4-aarch64.tar.gz --no-same-owner -C $DIR/bin --strip-components=1
[ -x $DIR/bin/uv ] || exit 1
$DIR/bin/windmill --version || exit 1
