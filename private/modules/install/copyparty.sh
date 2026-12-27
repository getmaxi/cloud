#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# Thumbnails, audio tags, hashed passwords, sftp/tftp: the optional dependencies of copyparty
cd /home/ai
"$PIPSH" -f $DIR -s
PIP_CONFIG_FILE=/dev/null $DIR/bin/pip install "copyparty[thumbnails,audiotags,pwhash,ftpd,tftpd]==${VERSION#v}" || exit 1
$DIR/bin/copyparty --version || exit 1
