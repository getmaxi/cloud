#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The tree of the arm64 package
cd /home/ai/build
FILE=AudioMuse-AI-aarch64-linux.deb
WGET https://github.com/NeptuneHub/AudioMuse-AI/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
dpkg -x $FILE $DIR || exit 1
[ -n "$(ls $DIR)" ] || exit 1
