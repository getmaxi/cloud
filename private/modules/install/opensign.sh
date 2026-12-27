#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# It needs MongoDB
B=/home/ai/build/$MODULE
FILE=opensign-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/OpenSignLabs/OpenSign/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
cd $B/apps/OpenSign
# With its peers: konva, onnxruntime-web and events (of parse, else an empty page)
npm install || exit 1
[ -d node_modules/events ] && [ -d node_modules/konva ] && [ -d node_modules/onnxruntime-web ] || exit 1
npm run build || exit 1
cd $B/apps/OpenSignServer
npm install --omit=dev || exit 1
rm -rf $DIR
mkdir -p $DIR
cp -a $B/apps/OpenSignServer $DIR/server
# Its address is in the code
sed -i "s#http://localhost:8080#http://localhost:8403#" $DIR/server/Utils.js $DIR/server/cloud/parsefunction/sendMailWithAttachment.js
sed -i "s/'0.0.0.0', function/'127.0.0.1', function/" $DIR/server/index.js
grep -q "'127.0.0.1', function" $DIR/server/index.js || exit 1
# The local mail server: no user, no TLS (its certificate isn't the one of 127.0.0.1)
sed -i "s/secure: smtpsecure,/secure: smtpsecure, ignoreTLS: !smtpsecure,/" $DIR/server/index.js $DIR/server/cloud/parsefunction/sendMailv3.js $DIR/server/cloud/parsefunction/sendSystemMail.js $DIR/server/cloud/parsefunction/sendMailWithAttachment.js
grep -q "ignoreTLS" $DIR/server/index.js || exit 1
cp -a $B/apps/OpenSign/build $DIR/web || cp -a $B/apps/OpenSign/dist $DIR/web
# Its page: the starting page while its server is hibernated
[ -f $DIR/web/index.html ] || exit 1
