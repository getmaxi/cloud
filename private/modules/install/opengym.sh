#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# api (express) in $DIR/api, the web app (static, Apache2 as its nginx: /api to the api) in $DIR/web, the exercise media in it
B=/home/ai/build/$MODULE
FILE=opengym-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/DuarteSantos8/openGym/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
cd $B/api
npm ci --omit=dev --omit=optional || exit 1
cd $B/frontend
npm ci --ignore-scripts || exit 1
APP_BUILD=$VERSION npm run build || exit 1
rm -rf $DIR
mkdir -p $DIR
cp -a $B/api $DIR/api
cp -a $B/frontend/dist $DIR/web
[ -d $B/catalogue/media ] && cp -a $B/catalogue/media $DIR/web/exercise-media
[ -f $DIR/web/index.html ] && [ -d $DIR/api/node_modules ] || exit 1
