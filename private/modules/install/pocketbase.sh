#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=pocketbase_${VERSION#v}_linux_arm64.zip
WGET https://github.com/pocketbase/pocketbase/releases/download/${VERSION}/$FILE
unzip -o $FILE pocketbase -d /usr/local/bin || exit 1
chmod 755 /usr/local/bin/pocketbase
pocketbase --version || exit 1
