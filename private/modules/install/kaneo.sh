#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=kaneo-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/usekaneo/kaneo/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export CI=true HUSKY=0 NODE_OPTIONS=--max-old-space-size=4096 npm_config_engine_strict=false
pnpm install --frozen-lockfile || exit 1
for P in packages/email packages/permissions packages/importers apps/api; do
	(cd $P && pnpm run build) || exit 1
done
(cd apps/web && VITE_API_URL=KANEO_API_URL VITE_CLIENT_URL=KANEO_CLIENT_URL pnpm run build) || exit 1
mv apps/web/dist web.dist
sed -i 's/"prepare": "husky"/"prepare": ""/' package.json
pnpm install --prod --frozen-lockfile --no-optional || exit 1
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
# The port is fixed and on all the addresses
sed -i -e 's/^}, port = 1337) {/}, port = Number(process.env.PORT || 1337)) {/' -e 's/^      fetch: requests.fetch,/&\n      hostname: "127.0.0.1",/' $DIR/apps/api/dist/index.js
[ -d $DIR/apps/api/dist ] && [ -f $DIR/web.dist/index.html ] || exit 1
# The local mail server: no user, no TLS (its certificate isn't the one of 127.0.0.1)
F=$DIR/packages/email/dist/smtp-config.js
sed -i 's/ignoreTLS: false,/ignoreTLS: env.SMTP_REQUIRE_TLS === "false",/' $F
grep -q "ignoreTLS: env" $F || exit 1
