#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

mkdir -p $DIR
cd $DIR
npm init -y
npm install node-red@${VERSION} || exit 1
[ -x $DIR/node_modules/.bin/node-red ] || exit 1
