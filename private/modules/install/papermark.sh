#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# NOT INSTALLED (2026-12-25): it needs accounts of cloud services (Hanko, Upstash, QStash, Tinybird, trigger.dev), the build stops
# without the Hanko key
exit 1

B=/home/ai/build/$MODULE
FILE=papermark-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/mfts/papermark/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export NEXT_TELEMETRY_DISABLED=1 NODE_OPTIONS=--max-old-space-size=6144
export NEXTAUTH_SECRET=build NEXTAUTH_URL=http://localhost:3000 NEXT_PUBLIC_BASE_URL=http://NEXT_PUBLIC_BASE_URL_PLACEHOLDER
export NEXT_PUBLIC_MARKETING_URL=http://localhost:3000 NEXT_PUBLIC_APP_BASE_HOST=localhost NEXT_PUBLIC_WEBHOOK_BASE_HOST=webhook.localhost
export POSTGRES_PRISMA_URL=postgresql://build:build@localhost:5432/build POSTGRES_PRISMA_URL_NON_POOLING=postgresql://build:build@localhost:5432/build
# Any host but localhost and papermark.com is a custom domain of a customer, without the app: not on a box
sed -i 's/if (isCustomDomain(host || ""))/if (process.env.CUSTOM_DOMAINS \&\& isCustomDomain(host || ""))/' middleware.ts
grep -q CUSTOM_DOMAINS middleware.ts || exit 1
npm ci --legacy-peer-deps || exit 1
npm run build || exit 1
rm -rf .next/cache
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
[ -d $DIR/.next ] || exit 1
