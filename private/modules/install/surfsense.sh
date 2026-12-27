#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# surfsense_local: the web app (pnpm) and the api (uv, python 3.13), as its docker image. Same folders as the sources: the api
# uses a plugin of backend/. The local model runtimes aren't fetched: aiRouting
B=/home/ai/build/$MODULE
FILE=surfsense-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/MODSetter/SurfSense/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
cd /home/ai/build
WGET https://github.com/astral-sh/uv/releases/download/0.13.4/uv-aarch64-unknown-linux-gnu.tar.gz uv-0.13.4-aarch64.tar.gz
mkdir -p /home/ai/build/cache/bin
tar -xzf uv-0.13.4-aarch64.tar.gz -C /home/ai/build/cache/bin --strip-components=1
export PATH=/home/ai/build/cache/bin:$PATH UV_CACHE_DIR=/home/ai/build/cache/uv UV_LINK_MODE=copy UV_PYTHON_DOWNLOADS=0
cd $B/surfsense_local/frontend
export NODE_OPTIONS=--max-old-space-size=4096
pnpm install --frozen-lockfile || exit 1
# The api on the address of the page. No VITE_SURFSENSE_RUNTIME=docker: its password screen is the one of the box
VITE_API_BASE=/api VITE_SURFSENSE_VERSION="$(cat ../VERSION)" pnpm build || exit 1
rm -rf $DIR
mkdir -p $DIR/backend
cp -a $B/backend/plugins $DIR/backend/
rsync -a --exclude node_modules $B/surfsense_local $DIR/
cd $DIR/surfsense_local/backend
# Its search wants a python with the loadable extensions of SQLite
uv sync --frozen --no-dev --python /usr/bin/python3.13 || exit 1
.venv/bin/python -c 'import sqlite3; sqlite3.Connection.enable_load_extension' || exit 1
# The models of the image: search and parsing of the documents
for I in fetch_embedding_model fetch_docling_models fetch_silero_vad; do
	.venv/bin/python scripts/$I.py models || exit 1
done
# Its page: the starting page while its server is hibernated
[ -f $DIR/surfsense_local/frontend/dist/index.html ] || exit 1
