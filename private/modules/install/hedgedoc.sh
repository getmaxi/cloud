#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=hedgedoc-${VERSION}.tar.gz
WGET https://github.com/hedgedoc/hedgedoc/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
tar -xzf $FILE -C $DIR --strip-components=1 || exit 1
cd $DIR
corepack yarn workspaces focus --production || exit 1
ln -sfn /disk/admin/modules/hedgedoc/config.json config.json
[ -d node_modules/express ] || exit 1
