#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=reactiveresume-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/amruthpillai/reactive-resume/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export CI=true VP_GIT_HOOKS=0 npm_config_engine_strict=false NODE_OPTIONS=--max-old-space-size=4096
pnpm --filter reactive-resume --filter 'web...' --filter 'server...' --filter '@reactive-resume/tooling...' install --frozen-lockfile || exit 1
pnpm exec vp run --filter web --filter server bundle || exit 1
rm -rf $DIR
mkdir -p $DIR/apps/web
pnpm --filter server deploy --prod $DIR/apps/server || exit 1
[ -d $DIR/apps/server/dist ] || cp -a apps/server/dist $DIR/apps/server/
cp -a apps/web/dist $DIR/apps/web/
cp -a migrations $DIR/
[ ! -d apps/web/dist-prerender ] || cp -a apps/web/dist-prerender $DIR/apps/web/
# It listens on all the addresses
sed -i 's/^\t*fetch: app.fetch,$/&\n\t\thostname: "127.0.0.1",/' $DIR/apps/server/dist/index.mjs
[ -f $DIR/apps/server/dist/index.mjs ] || exit 1
# The local mail server: no user, no TLS (its certificate isn't the one of 127.0.0.1)
F=$(grep -l "nodemailer.createTransport" $DIR/apps/server/dist/*.mjs)
sed -i -e 's/if (!host || !user || !pass || !from)/if (!host || !from)/' -e 's/requireTLS: true,/requireTLS: !!user, ignoreTLS: !user,/' -e 's/auth: {$/auth: user \&\& {/' $F
grep -q "ignoreTLS: !user" $F || exit 1
