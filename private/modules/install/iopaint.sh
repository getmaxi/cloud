#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai
"$PIPSH" -f $DIR -s -v 3.11
# The CPU torch first: from PyPI, torch on aarch64 pulls the CUDA wheels (triton, nvidia-*: gigabytes,
# "No space left on device"); downloads in the build folder, not the tmpfs /tmp
mkdir -p /home/ai/build/tmp
export TMPDIR=/home/ai/build/tmp
# torchvision with it: the one of PyPI doesn't match (operator torchvision::nms does not exist). Pinned: torch 2.16 has no
# torch.jit.load, which loads the lama model
$DIR/bin/pip install torch==2.12.0 torchvision==0.27.0 --index-url https://download.pytorch.org/whl/cpu || exit 1
$DIR/bin/pip install iopaint==$VERSION || exit 1
unset TMPDIR
