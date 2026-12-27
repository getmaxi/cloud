#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=mcpjungle_Linux_arm64.tar.gz
WGET https://github.com/mcpjungle/MCPJungle/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
tar -xzf $FILE -C $DIR || exit 1
$DIR/mcpjungle version || exit 1
