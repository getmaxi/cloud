#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=dist-${VERSION#v}.zip
WGET https://github.com/alam00000/bentopdf/releases/download/${VERSION}/$FILE
rm -rf $DIR /home/ai/build/$MODULE
mkdir -p /home/ai/build/$MODULE
unzip -q $FILE -d /home/ai/build/$MODULE || exit 1
# With or without a dist folder in the archive
if [ -d /home/ai/build/$MODULE/dist ]; then
	mv /home/ai/build/$MODULE/dist $DIR
else
	mv /home/ai/build/$MODULE $DIR
fi
rm -rf /home/ai/build/$MODULE
[ -f $DIR/index.html ] || exit 1
