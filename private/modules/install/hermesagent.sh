#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# As the Dockerfile of the project without its containers and package manager (pm): the python 3.14 venv of uv.lock, the web
# dashboard and the terminal UI (pnpm workspace). HERMES_HOME (config, memory, skills) is on /disk
apt-get -y install build-essential ripgrep ffmpeg libffi-dev
B=/home/ai/build/$MODULE
FILE=hermesagent-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/NousResearch/hermes-agent/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
cd /home/ai/build
WGET https://github.com/astral-sh/uv/releases/download/0.13.4/uv-aarch64-unknown-linux-gnu.tar.gz uv-0.13.4-aarch64.tar.gz
mkdir -p /home/ai/build/cache/bin
tar -xzf uv-0.13.4-aarch64.tar.gz -C /home/ai/build/cache/bin --strip-components=1
export PATH=/home/ai/build/cache/bin:$PATH UV_CACHE_DIR=/home/ai/build/cache/uv UV_LINK_MODE=copy UV_PYTHON_DOWNLOADS=0
rm -rf $DIR
mkdir -p $DIR
rsync -a $B/ $DIR/
cd $DIR
# kittentts and neutts need torch with CUDA
uv sync --frozen --all-extras --no-extra kittentts --no-extra neutts --no-dev --python /usr/local/bin/python3.14 || exit 1
.venv/bin/python -I scripts/generate_icons.py --source $B --out $B/icons || exit 1
cd $B
# package.json wants node 26 and its own pnpm, the image has node 24
jq 'del(.engines) | del(.scripts.preinstall)' package.json > package.json.new && mv package.json.new package.json
sed -i 's/^engineStrict: true/engineStrict: false/' pnpm-workspace.yaml
CI=true pnpm install --frozen-lockfile --filter . --filter web... --filter hermes-tui... || exit 1
rm -rf "${DIR:?}"/ui-tui "${DIR:?}"/hermes_cli/web_dist
node scripts/build/tui.mjs --source $B --out $DIR/ui-tui || exit 1
node scripts/build/web.mjs --source $B --icons $B/icons --out $DIR/hermes_cli/web_dist || exit 1
$DIR/.venv/bin/hermes --version || exit 1
[ -f $DIR/hermes_cli/web_dist/index.html ] || exit 1
