#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# As the Dockerfile: api, worker, engine and web (bun workspace), only the community pieces listed there are bundled,
# the others are installed from npm when used
B=/home/ai/build/$MODULE
FILE=activepieces-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/activepieces/activepieces/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export NODE_OPTIONS=--max-old-space-size=4096
# redis-memory-server (tests) downloads and compiles a redis otherwise
export REDISMS_DISABLE_POSTINSTALL=1
bun install --frozen-lockfile || exit 1
npx turbo run build --concurrency=1 --filter=web --filter=@activepieces/engine --filter=api --filter=worker || exit 1
node -e "const {getMigrations} = require('./packages/server/api/dist/src/app/database/postgres-connection'); process.stdout.write(JSON.stringify(getMigrations().map(M => new M().name)));" > packages/server/api/dist/src/migration-manifest.json || exit 1
rm -rf node_modules packages/web packages/cli packages/tests-e2e packages/ee
find packages/pieces/community -mindepth 1 -maxdepth 1 -type d ! -name slack ! -name square ! -name facebook-leads ! -name intercom ! -name microsoft-teams-bot -exec rm -rf {} +
node -e "const fs=require('fs');const p=JSON.parse(fs.readFileSync('package.json','utf8'));p.workspaces=p.workspaces.filter(w=>fs.existsSync(w.replace('/*','')));fs.writeFileSync('package.json',JSON.stringify(p,null,2))"
rm -f bun.lock
bun install --production || exit 1
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
[ -d $DIR/dist/packages/web ] && [ -d $DIR/packages/server/api/dist ] || exit 1
# It listens on all the addresses
sed -i "s/host: '::',/host: '127.0.0.1',/" $DIR/packages/server/api/dist/src/main.js
# The worker writes the pieces and the code of the flows in ./cache
ln -s /disk/admin/modules/activepieces/cache $DIR/cache
# It copies the source map of its engine there: modules-clean.sh removes all the source maps
sed -i '/main\.js\.map/d' $DIR/packages/server/sandbox/dist/src/lib/cache/engine/engine-installer.js
# The local mail server: no user, no TLS (its certificate isn't the one of 127.0.0.1)
F=$DIR/packages/server/api/dist/src/app/ee/helper/email/email-sender/smtp-email-sender.js
sed -i -e 's/\(AppSystemProp.SMTP_PORT\), [a-zA-Z_0-9.]*SMTP_USERNAME, [a-zA-Z_0-9.]*SMTP_PASSWORD\]/\1]/' -e 's/^        auth: {$/        ignoreTLS: !system_1.system.get(system_props_1.AppSystemProp.SMTP_USERNAME),\n        auth: system_1.system.get(system_props_1.AppSystemProp.SMTP_USERNAME) \&\& {/' $F
grep -q "SMTP_PORT\]" $F && grep -q "ignoreTLS" $F || exit 1
