#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai
"$PIPSH" -f $DIR -s -v 3.11
# The CPU torch first: from PyPI, torch on aarch64 pulls the CUDA wheels (triton, nvidia-*: gigabytes,
# "No space left on device"); downloads in the build folder, not the tmpfs /tmp
mkdir -p /home/ai/build/tmp
export TMPDIR=/home/ai/build/tmp
$DIR/bin/pip install torch --index-url https://download.pytorch.org/whl/cpu || exit 1
$DIR/bin/pip install iopaint==$VERSION || exit 1
unset TMPDIR
