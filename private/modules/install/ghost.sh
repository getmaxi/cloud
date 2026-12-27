#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The release archive of the project (admin and themes built), with its production dependencies. content/ and
# config.production.json are on /disk
FILE=ghost-${VERSION#v}.tgz
cd /home/ai/build
WGET https://github.com/TryGhost/Ghost/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
tar -xzf $FILE -C $DIR --strip-components=1 || exit 1
cd $DIR
CI=true pnpm install --prod --frozen-lockfile --config.dangerouslyAllowAllBuilds=true --config.engineStrict=false || exit 1
mv content content.bak
ln -sf /disk/admin/modules/ghost/content content
ln -sf /disk/admin/modules/ghost/config.production.json config.production.json
[ -d node_modules/express ] || exit 1
