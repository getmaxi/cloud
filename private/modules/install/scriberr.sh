#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=scriberr-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/rishikanthc/Scriberr/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
WGET https://github.com/astral-sh/uv/releases/download/0.13.4/uv-aarch64-unknown-linux-gnu.tar.gz uv-0.13.4-aarch64.tar.gz
cd $B
# The released binary downloads all its models (some for NVIDIA only) before it answers: WhisperX and PyAnnote are in the image,
# checked in the background
sed -i 's/^\treturn u.unifiedService.Initialize(ctx)$/\tgo u.unifiedService.Initialize(ctx)\n\treturn nil/' internal/transcription/queue_integration.go
grep -q "go u.unifiedService.Initialize" internal/transcription/queue_integration.go || exit 1
for I in Parakeet Canary Sortformer; do
	sed -i "/adapters.New${I}Adapter(nvidiaEnvPath)/d" cmd/server/main.go
done
sed -i -E '/Register(Transcription|Diarization)Adapter\("(parakeet|canary|sortformer)",$/d; /nvidiaEnvPath := /d' cmd/server/main.go
grep -q "nvidiaEnvPath" cmd/server/main.go && exit 1
cd web/frontend
npm ci || exit 1
npm run build || exit 1
cd $B
rm -rf internal/web/dist
cp -a web/frontend/dist internal/web/dist
mkdir -p $B/out
CGO_ENABLED=0 go build -o $B/out/scriberr cmd/server/main.go || exit 1
rm -rf $DIR
mkdir -p $DIR/env/pyannote $DIR/bin
cp $B/out/scriberr $DIR/scriberr
tar -xzf /home/ai/build/uv-0.13.4-aarch64.tar.gz -C $DIR/bin --strip-components=1
export PATH=$DIR/bin:$PATH UV_CACHE_DIR=/home/ai/build/cache/uv UV_LINK_MODE=copy UV_PYTHON_DOWNLOADS=0
# As whisperx_adapter.go
cd $DIR/env
git clone --depth 1 https://github.com/m-bain/WhisperX.git || exit 1
cd WhisperX
sed -i 's/ctranslate2<4.5.0/ctranslate2==4.6.0/' pyproject.toml
# It asks for 3.10, which isn't in the image. uv run reads the same file
echo 3.12 > .python-version
uv sync --all-extras || exit 1
rm -rf .git
# As pyannote_adapter.go
cd $DIR/env/pyannote
awk '/pyprojectContent := `/ { sub(/.*`/, ""); P = 1 } P && /^`$/ { exit } P { print }' $B/internal/transcription/adapters/pyannote_adapter.go > pyproject.toml
# pyannote.audio asks for torchcodec 0.7, which has no wheel for arm64: a later one without CUDA, with its torch
sed -i 's/^\[tool.uv.sources\]$/&\ntorchcodec = { index = "pytorch-cpu" }/' pyproject.toml
cat >> pyproject.toml << EOF2

[tool.uv]
required-environments = ["sys_platform == 'linux' and platform_machine == 'aarch64'"]
override-dependencies = ["torchcodec==0.13.0", "torch==2.12.0", "torchaudio==2.11.0"]
EOF2
# torchcodec needs a libpython.so: only the one of Debian has it
echo 3.13 > .python-version
uv sync || exit 1
# Written at each start
ln -s /disk/admin/modules/scriberr/pyannote_diarize.py pyannote_diarize.py
$DIR/env/WhisperX/.venv/bin/python -c "import whisperx" || exit 1
$DIR/env/pyannote/.venv/bin/python -c "import torchcodec; from pyannote.audio import Pipeline" || exit 1
[ -x $DIR/scriberr ] || exit 1
