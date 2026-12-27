#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# As packages/twenty-docker/twenty/Dockerfile: server and front built in one yarn workspace, then the production node_modules
B=/home/ai/build/$MODULE
FILE=twenty-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/twentyhq/twenty/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
corepack enable
# The rules check of yarn needs a dev package, gone after the last focus
export YARN_ENABLE_CONSTRAINTS_CHECKS=false
export NODE_OPTIONS=--max-old-space-size=8192 NX_DAEMON=false CI=true
# node-ical 0.20.1 of the lockfile was removed from npm: 0.20.0, the only change of the lockfile
sed -i 's/"node-ical": "^0.20.1"/"node-ical": "0.20.0"/' packages/twenty-server/package.json
yarn install --no-immutable || exit 1
npx nx run twenty-server:lingui:extract && npx nx run twenty-server:lingui:compile || exit 1
npx nx run twenty-emails:lingui:extract && npx nx run twenty-emails:lingui:compile || exit 1
npx nx run twenty-server:build || exit 1
npx nx run twenty-front:lingui:extract && npx nx run twenty-front:lingui:compile || exit 1
npx nx build twenty-front || exit 1
[ -f packages/twenty-front/build/index.html ] || exit 1
yarn workspaces focus --production twenty-emails twenty-shared twenty-client-sdk twenty-server || exit 1
rm -rf $DIR
mkdir -p $DIR/packages/twenty-front
cp -a package.json yarn.lock .yarnrc.yml .yarn tsconfig.base.json nx.json node_modules $DIR/
for P in twenty-server twenty-emails twenty-shared twenty-client-sdk; do
	rsync -a --exclude src $B/packages/$P $DIR/packages/
done
rm -rf "${DIR:?}"/packages/twenty-server/dist/front
cp -a packages/twenty-front/build $DIR/packages/twenty-server/dist/front
# It listens on all the addresses
sed -i "s/\.listen(twentyConfigService\.get('NODE_PORT'))/.listen(twentyConfigService.get('NODE_PORT'), '127.0.0.1')/" $DIR/packages/twenty-server/dist/main.js
grep -q "NODE_PORT'), '127.0.0.1'" $DIR/packages/twenty-server/dist/main.js || exit 1
