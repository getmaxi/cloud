#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# server (fastify) and client (Next.js). It needs clickhouse, PostgreSQL and Redis
B=/home/ai/build/$MODULE
FILE=rybbit-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/rybbit-io/rybbit/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
# The port and address of the server are not settings
sed -i 's/port: 3001, host: "0.0.0.0"/port: Number(process.env.PORT), host: "127.0.0.1"/' server/src/index.ts
grep -q 'process.env.PORT' server/src/index.ts || exit 1
# Its connections are closed when it wakes from its checkpoint: without this handler, the server exits
sed -i '/database: new pg.Pool({/,/^  }),/s/^  }),/  }).on("error", (e) => console.error("postgresql: " + e.message)),/' server/src/lib/auth.ts
grep -q '}).on("error"' server/src/lib/auth.ts || exit 1
export NEXT_TELEMETRY_DISABLED=1 NODE_OPTIONS=--max-old-space-size=4096 CI=true
pnpm install --frozen-lockfile || exit 1
[ -d shared ] && (cd shared && pnpm run build)
(cd server && pnpm run build) || exit 1
(cd client && NEXT_PUBLIC_BACKEND_URL=http://NEXT_PUBLIC_BACKEND_URL_PLACEHOLDER pnpm run build) || exit 1
rm -rf client/.next/cache
# The browser calls the server on the address of the page
grep -rl http://NEXT_PUBLIC_BACKEND_URL_PLACEHOLDER client/.next | xargs sed -i 's#http://NEXT_PUBLIC_BACKEND_URL_PLACEHOLDER##g'
# The standalone server of Next.js wants them beside it
cp -a client/.next/static client/.next/standalone/client/.next/
cp -a client/public client/.next/standalone/client/
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
[ -d $DIR/server/dist ] && [ -d $DIR/client/.next ] || exit 1
