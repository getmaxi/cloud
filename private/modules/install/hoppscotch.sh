#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# As prod.Dockerfile: the backend (NestJS + prisma), the web app and the admin dashboard (static, for the subpath /admin)
B=/home/ai/build/$MODULE
FILE=hoppscotch-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/hoppscotch/hoppscotch/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export DATABASE_URL=postgresql://placeholder:placeholder@localhost:5432/placeholder HOPP_ALLOW_RUNTIME_ENV=true
# The base URLs of the web app come from .env, also at build
cp .env.example .env
export NODE_OPTIONS=--max-old-space-size=4096
pnpm install --frozen-lockfile || exit 1
cd $B/packages/hoppscotch-backend
pnpm exec prisma generate || exit 1
pnpm run build || exit 1
rm -rf $DIR
mkdir -p $DIR
cd $B/packages/hoppscotch-selfhost-web
pnpm run generate || exit 1
cp -a dist $DIR/web
cd $B/packages/hoppscotch-sh-admin
pnpm run build --outDir dist-subpath-access --base /admin/ || exit 1
cp -a dist-subpath-access $DIR/admin
# Last: a pnpm command in the deployed tree would use another pnpm version and link the workspace again
cd $B
pnpm --filter=hoppscotch-backend deploy $DIR/backend --prod --legacy || exit 1
(cd $DIR/backend && node_modules/.bin/prisma generate) || exit 1
# Only reached through Apache2
sed -i "s/await app.listen(configService.get('PORT') || 3170)/await app.listen(configService.get('PORT') || 3170, '127.0.0.1')/" $DIR/backend/dist/src/main.js
grep -q "3170, '127.0.0.1'" $DIR/backend/dist/src/main.js || exit 1
# Their configuration is written in index.html: on /disk, by the reset
mv $DIR/admin $DIR/web/admin
for I in web web/admin; do
	mv $DIR/$I/index.html $DIR/$I/index.orig.html
	ln -s /disk/admin/modules/hoppscotch/$I/index.html $DIR/$I/index.html
	# Its page: the starting page while its server is hibernated
done
[ -f $DIR/web/index.orig.html ] && [ -f $DIR/web/admin/index.orig.html ] && [ -f $DIR/backend/dist/src/main.js -o -f $DIR/backend/dist/main.js ] || exit 1
