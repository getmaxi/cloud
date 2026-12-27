#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
FILE=grocy_${VERSION#v}.zip
WGET https://github.com/grocy/grocy/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
unzip -q -o $FILE -d $DIR || exit 1
# The login page encodes the password in base64, which mod_app cannot replace for the autologin: sent plain, over https
sed -i 's/name="password_base64"/name="password"/' $DIR/views/login.blade.php
sed -i 's/btoa(String.fromCharCode(\.\.\.new TextEncoder().encode(\$("#password_input").val())))/$("#password_input").val()/' $DIR/public/viewjs/login.js
mv $DIR/data $DIR/data.bak
ln -sfn /disk/admin/modules/grocy/data $DIR/data
[ -f $DIR/public/index.php ] || exit 1
