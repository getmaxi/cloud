#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# chromium, ffmpeg, node of the system; single-file and readability extractors in $DIR/node
apt-get -y install chromium ffmpeg ripgrep libldap2-dev libsasl2-dev
cd /home/ai
"$PIPSH" -f $DIR -s
PIP_CONFIG_FILE=/dev/null $DIR/bin/pip install "archivebox[sonic,ldap]==${VERSION#v}" yt-dlp || exit 1
mkdir -p $DIR/node
npm install --prefix $DIR/node single-file-cli readability-extractor @postlight/parser || exit 1
$DIR/bin/archivebox version --quiet || $DIR/bin/pip show archivebox || exit 1
