#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The calibre of Debian does the conversions
apt-get -y install calibre libldap2-dev libsasl2-dev libmagic1 imagemagick inotify-tools sqlite3 zip
FILE=calibrewebautomated-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/crocodilestick/Calibre-Web-Automated/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $DIR
mkdir $DIR
tar -xzf $FILE -C $DIR --strip-components=1 || exit 1
cd $DIR
"$PIPSH" -f $DIR/venv -s
export PIP_CONFIG_FILE=/dev/null
$DIR/venv/bin/pip install -r requirements.txt || exit 1
$DIR/venv/bin/pip install -r optional-requirements.txt || exit 1
mkdir -p $DIR/bin $DIR/metadata_change_logs $DIR/metadata_temp
FILE=kepubify-4.0.4-arm64
cd /home/ai/build
WGET https://github.com/pgaskin/kepubify/releases/download/v4.0.4/kepubify-linux-arm64 $FILE
install -m 755 $FILE $DIR/bin/kepubify || exit 1
# As its Dockerfile: compiled translations and the plugin for KOReader. The services of s6 run by systemd as admin
cd $DIR
for PO in cps/translations/*/LC_MESSAGES/messages.po; do
	$DIR/venv/bin/pybabel compile -f -i "$PO" -o "${PO%.po}.mo" 2> /dev/null
done
(cd koreader/plugins && zip -qr $DIR/cps/static/koplugin.zip cwasync.koplugin)
grep -rl "abc:abc\|s6-setuidgid abc" root scripts cps --include=run --include=*.py --include=*.sh | xargs sed -i -e "s/abc:abc/admin:admin/g" -e "s/s6-setuidgid abc //g"
echo "$VERSION" > $DIR/CWA_RELEASE
