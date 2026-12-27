#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

apt-get -y install ffmpeg libsndfile1 cifs-utils
cd /home/ai/build
WGET https://github.com/astral-sh/uv/releases/download/0.13.4/uv-aarch64-unknown-linux-gnu.tar.gz uv-0.13.4-aarch64.tar.gz
mkdir -p /home/ai/build/cache/bin
tar -xzf uv-0.13.4-aarch64.tar.gz -C /home/ai/build/cache/bin --strip-components=1
export PATH=/home/ai/build/cache/bin:$PATH UV_CACHE_DIR=/home/ai/build/cache/uv UV_LINK_MODE=copy UV_PYTHON_DOWNLOADS=0
rm -rf $DIR
/usr/local/bin/python3.14 -m venv $DIR || exit 1
FILE=music_assistant-${VERSION}-py3-none-any.whl
WGET https://github.com/music-assistant/server/releases/download/${VERSION}/$FILE
# torch without CUDA, 3.5 GB less
PIP_CONFIG_FILE=/dev/null uv pip install --torch-backend cpu --python $DIR/bin/python --prerelease allow "$(readlink -f $FILE)" || exit 1
# It installs the packages of a provider at its first use: all now, the image is read-only (the profiler wants git)
jq -r '.requirements[]?' $DIR/lib/python3*/site-packages/music_assistant/providers/*/manifest.json | grep -v "^yappi" | sort -u > /home/ai/build/musicassistant.txt
PIP_CONFIG_FILE=/dev/null uv pip install --torch-backend cpu --python $DIR/bin/python --prerelease allow -r /home/ai/build/musicassistant.txt || exit 1
# It wants ffmpeg 8 or later, Debian has 7
FILE=ffmpeg-n8.1-latest-linuxarm64-gpl-8.1.tar.xz
WGET https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/$FILE
tar -xf $FILE -C $DIR --no-same-owner --strip-components=1 --wildcards '*/bin/ffmpeg' '*/bin/ffprobe' || exit 1
[ -x $DIR/bin/mass ] || exit 1
