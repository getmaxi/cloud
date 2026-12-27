#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

FILE=mirotalk-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/miroslavpejic85/mirotalk/archive/${VERSION}.tar.gz $FILE
rm -rf $DIR
mkdir $DIR
tar -xzf $FILE -C $DIR --strip-components=1 || exit 1
cd $DIR
npm ci --omit=dev || exit 1
cp app/src/config.template.js app/src/config.js || exit 1
ln -sfn /disk/admin/modules/mirotalk/env .env
# On all the addresses otherwise
sed -i 's/^server.listen(port, null, /server.listen(port, "127.0.0.1", /' $DIR/app/src/server.js
[ -d node_modules/express ] || exit 1
