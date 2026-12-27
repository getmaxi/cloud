#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The release archive of the project (with its own node)
cd /home/ai/build
FILE=code-server-${VERSION#v}-linux-arm64.tar.gz
WGET https://github.com/coder/code-server/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
tar -xzf $FILE -C $DIR --strip-components=1 || exit 1
$DIR/bin/code-server --version || exit 1
