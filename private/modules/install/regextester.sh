#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# Static page, no build. The GoatCounter tracker of the author's GitHub page is removed (the page says nothing is sent anywhere)
cd /home/ai/build/cache/clone/regextester
rm -rf $DIR
mkdir -p $DIR
cp -a index.html app.js explain.js site.js sw.js worker.js styles.css icon.svg icons manifest.webmanifest LICENSE $DIR/
sed -i -e '/goatcounter/d' $DIR/index.html
grep -q "gc.zgo.at" $DIR/index.html && exit 1
[ -f $DIR/index.html ] || exit 1
