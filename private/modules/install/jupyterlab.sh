#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai
"$PIPSH" -f $DIR -s
PIP_CONFIG_FILE=/dev/null $DIR/bin/pip install jupyterlab==${VERSION#v} || exit 1
$DIR/bin/jupyter lab --version || exit 1
