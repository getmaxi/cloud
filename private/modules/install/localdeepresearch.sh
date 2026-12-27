#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# From PyPI (built web app in the wheel). searxng is a module
cd /home/ai
"$PIPSH" -f $DIR -v 3.12 -s
export PIP_CONFIG_FILE=/dev/null TMPDIR=/home/ai/build/tmp
mkdir -p $TMPDIR
$DIR/bin/pip install torch --index-url https://download.pytorch.org/whl/cpu || exit 1
$DIR/bin/pip install local-deep-research==${VERSION#v} || exit 1
[ -x $DIR/bin/ldr-web ] || exit 1
