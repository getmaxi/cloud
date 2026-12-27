#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai
"$PIPSH" -f $DIR -v 3.12 -s
PIP_CONFIG_FILE=/dev/null $DIR/bin/pip install nanobot-ai==${VERSION#v} || exit 1
$DIR/bin/nanobot --version || exit 1
