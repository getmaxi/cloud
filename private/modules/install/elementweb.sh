#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=element-${VERSION}.tar.gz
WGET https://github.com/element-hq/element-web/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
tar -xzf $FILE -C $DIR --strip-components=1 || exit 1
# The homeserver is proxied on the same site, behind the authorization of the box: its cookie must be sent
grep -rl 'credentials:"omit"' $DIR/bundles --include=*.js | xargs sed -i 's/credentials:"omit"/credentials:"same-origin"/g'
ln -sfn /disk/admin/modules/elementweb/config.json $DIR/config.json
# Its page: the starting page while its server is hibernated
[ -f $DIR/index.html ] || exit 1
