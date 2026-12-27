#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

mkdir -p $DIR
cd $DIR
npm init -y
npm install meshcentral@${VERSION} || exit 1
# For its mails: installed at run time otherwise
npm install --omit=optional nodemailer@6.10.1 || exit 1
[ -f $DIR/node_modules/meshcentral/meshcentral.js ] || exit 1
