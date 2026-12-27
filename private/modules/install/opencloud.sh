#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=opencloud-${VERSION#v}-linux-arm64
WGET https://github.com/opencloud-eu/opencloud/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
install -m 755 $FILE $DIR/opencloud || exit 1
# Its exit code is an error when the server doesn't run
$DIR/opencloud version 2> /dev/null | grep -q "${VERSION#v}" || exit 1
