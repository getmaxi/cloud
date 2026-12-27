#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The two servers of rustdesk-server: hbbs (id/rendezvous) and hbbr (relay). The keys and the database are in the working directory
cd /home/ai/build
FILE=rustdesk-server-linux-arm64v8.zip
WGET https://github.com/rustdesk/rustdesk-server/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
unzip -o -j $FILE -d $DIR || exit 1
chmod 755 $DIR/hbbs $DIR/hbbr $DIR/rustdesk-utils
$DIR/hbbs --version || exit 1
