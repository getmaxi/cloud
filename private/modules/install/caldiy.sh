#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# As the Dockerfile: the web app only (no API v2). NEXT_PUBLIC_WEBAPP_URL is a placeholder in the build, replaced by the reset
# (scripts/replace-placeholder.sh)
B=/home/ai/build/$MODULE
FILE=caldiy-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/calcom/cal.diy/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
corepack enable
export NODE_OPTIONS=--max-old-space-size=8192 NEXT_TELEMETRY_DISABLED=1 CALCOM_TELEMETRY_DISABLED=1 BUILD_STANDALONE=true
export NEXT_PUBLIC_WEBAPP_URL=http://NEXT_PUBLIC_WEBAPP_URL_PLACEHOLDER NEXT_PUBLIC_LICENSE_CONSENT=agree
export DATABASE_URL=postgresql://build:build@localhost:5432/build DATABASE_DIRECT_URL=postgresql://build:build@localhost:5432/build
export NEXTAUTH_SECRET=secret CALENDSO_ENCRYPTION_KEY=secretsecretsecretsecretsecretse
yarn config set httpTimeout 1200000
yarn config set networkConcurrency 10
# This yarn can crash while it downloads (onCancel handler): the second one goes on with the packages already there
yarn install || yarn install || exit 1
yarn workspace @calcom/trpc run build || exit 1
yarn --cwd packages/embeds/embed-core workspace @calcom/embed-core run build || exit 1
yarn --cwd apps/web workspace @calcom/web run copy-app-store-static || exit 1
yarn --cwd apps/web workspace @calcom/web run build || exit 1
rm -rf apps/web/.next/cache
rm -rf $DIR
mkdir -p $DIR
# .yarn/cache: archives of the packages, already in node_modules
rsync -a --exclude .git --exclude /.yarn/cache --exclude /docs --exclude /example-apps $B/ $DIR/
[ -d $DIR/apps/web/.next ] || exit 1
