#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# NOT INSTALLED (2026-12-24): its dependency adalflow is quarantined on PyPI as malicious (MAL-2026-22343)
exit 1

# The api (python 3.11, fastapi) with its venv in $DIR/venv and the web app (Next.js standalone) in $DIR/web
B=/home/ai/build/$MODULE
FILE=deepwikiopen-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/AsyncFuncAI/deepwiki-open/archive/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
npm ci --legacy-peer-deps || exit 1
NEXT_TELEMETRY_DISABLED=1 NODE_OPTIONS=--max-old-space-size=4096 npm run build || exit 1
rm -rf $DIR
mkdir -p $DIR
cp -a .next/standalone $DIR/web
cp -a .next/static $DIR/web/.next/
cp -a public $DIR/web/
cp -a api $DIR/api
"$PIPSH" -f $DIR/venv -v 3.11 -s
export PIP_CONFIG_FILE=/dev/null
# poetry only writes the requirements: in a venv of the build
/usr/local/bin/python3.11 -m venv $B/poetry
$B/poetry/bin/pip install poetry==2.0.1 poetry-plugin-export || exit 1
(cd api && $B/poetry/bin/poetry export --without-hashes -o $B/req.txt) || exit 1
$DIR/venv/bin/pip install -r $B/req.txt || exit 1
[ -f $DIR/web/server.js ] || exit 1
