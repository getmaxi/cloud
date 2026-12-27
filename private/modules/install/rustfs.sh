#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=rustfs-linux-aarch64-gnu-v${VERSION}.zip
WGET https://github.com/rustfs/rustfs/releases/download/${VERSION}/$FILE
unzip -o -j $FILE rustfs -d /usr/local/bin || exit 1
chmod 755 /usr/local/bin/rustfs
rustfs --version || exit 1
