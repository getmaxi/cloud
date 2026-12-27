#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The services of docker/docker-compose.yml built natively: studio (Next.js), auth (go), postgres-meta and storage (node),
# postgrest (release binary). PostgreSQL and kong are modules. Not here: realtime, analytics (logflare), edge functions, supavisor.
AUTH=v2.193.0
META=v0.96.6
REST=v14.1
STORAGE=v1.33.0
[ -x /usr/local/bin/go ] || "$(dirname "$0")/golang.sh" || exit 1
rm -rf $DIR
mkdir -p $DIR/bin
cd /home/ai/build
FILE=postgrest-${REST}-ubuntu-aarch64.tar.xz
WGET https://github.com/PostgREST/postgrest/releases/download/${REST}/$FILE
tar -xJf $FILE -C $DIR/bin || exit 1
CLONE supabase/auth $AUTH supabase-auth || exit 1
(cd /home/ai/build/cache/clone/supabase-auth && CGO_ENABLED=0 GOPATH=/home/ai/go GOFLAGS=-modcacherw go build -trimpath -ldflags "-s -w" -o $DIR/bin/auth .) || exit 1
mkdir -p $DIR/auth
cp -a /home/ai/build/cache/clone/supabase-auth/migrations $DIR/auth/
CLONE supabase/postgres-meta $META supabase-meta || exit 1
(cd /home/ai/build/cache/clone/supabase-meta && npm ci && npm run build && npm prune --omit=dev) || exit 1
cp -a /home/ai/build/cache/clone/supabase-meta $DIR/meta
CLONE supabase/storage $STORAGE supabase-storage || exit 1
(cd /home/ai/build/cache/clone/supabase-storage && npm ci && npm run build && npm prune --omit=dev) || exit 1
cp -a /home/ai/build/cache/clone/supabase-storage $DIR/storage
# studio, as apps/studio/Dockerfile
B=/home/ai/build/$MODULE
FILE=supabase-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/supabase/supabase/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
npx -y turbo@2.9.14 prune studio --docker || exit 1
cp -a patches out/full/ 2> /dev/null
cp out/pnpm-lock.yaml out/full/
cd out/full
pnpm install --frozen-lockfile || exit 1
NEXT_TELEMETRY_DISABLED=1 NODE_OPTIONS=--max-old-space-size=6144 pnpm --filter studio exec next build || exit 1
# Next.js takes the top folder with a lockfile as root: the tree is in out/full
cp -a apps/studio/.next/standalone/out/full $DIR/studio || exit 1
cp -a apps/studio/.next/static $DIR/studio/apps/studio/.next/
cp -a apps/studio/public $DIR/studio/apps/studio/
cp -a $B/docker $DIR/docker
[ -f $DIR/studio/apps/studio/server.js ] && [ -x $DIR/bin/auth ] && [ -x $DIR/bin/postgrest ] || exit 1
