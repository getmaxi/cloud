#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=apache-answer-${VERSION#v}-bin-linux-arm64.tar.gz
WGET https://github.com/apache/answer/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
tar -xzf $FILE -C $DIR || exit 1
[ -f $DIR/answer ] || mv $DIR/*/* $DIR/
chmod 755 $DIR/answer
$DIR/answer --version || exit 1
