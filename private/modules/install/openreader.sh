#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=openreader-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/richardr1126/openreader/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export NEXT_TELEMETRY_DISABLED=1 NODE_OPTIONS=--max-old-space-size=4096 CI=true npm_config_engine_strict=false
pnpm install --frozen-lockfile || exit 1
pnpm compute:build || exit 1
# Read by the build but not kept: the reset writes the real ones
export AUTH_SECRET=build-placeholder-secret-value-32chars BASE_URL=http://localhost:3003
pnpm exec next build || exit 1
rm -rf .next/cache
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
cd $DIR
# The standalone server of Next.js wants them beside it; its data on /disk
cp -a .next/static .next/standalone/.next/
rm -rf .next/standalone/public docstore cache .next/standalone/.next/cache
cp -a public .next/standalone/
ln -s /disk/admin/modules/openreader/docstore docstore
ln -s /disk/admin/modules/openreader/cache .next/standalone/.next/cache
ln -s /disk/admin/modules/openreader/cache/route-cache .next/standalone/.next/server/route-cache
# The queue of its worker, as in its image
NATS=v2.11.17
FILE=nats-server-${NATS}-linux-arm64
cd /home/ai/build
WGET https://github.com/nats-io/nats-server/releases/download/${NATS}/$FILE.tar.gz
tar -xzf $FILE.tar.gz || exit 1
mkdir -p $DIR/bin
install -m 755 $FILE/nats-server $DIR/bin/ || exit 1
[ -f $DIR/.next/standalone/server.js ] && [ -f $DIR/packages/compute-worker/dist/server.js ] || exit 1
