#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=glance-linux-arm64.tar.gz
WGET https://github.com/glanceapp/glance/releases/download/${VERSION}/$FILE
tar -xzf $FILE -C /usr/local/bin glance || exit 1
glance --version || exit 1
