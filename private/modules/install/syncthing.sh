#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
WGET https://github.com/syncthing/syncthing/releases/download/v2.2.0/syncthing-linux-arm64-v2.2.0.tar.gz
tar -xpf syncthing-linux*
mv syncthing-linux*/syncthing /usr/local/bin
