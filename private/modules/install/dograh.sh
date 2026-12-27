#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The tag has the prefix dograh-
B=/home/ai/build/$MODULE
FILE=dograh-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/dograh-hq/dograh/archive/refs/tags/dograh-${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B/ui
export NEXT_TELEMETRY_DISABLED=1 NODE_OPTIONS=--max-old-space-size=4096
npm ci || exit 1
npm run build || exit 1
rm -rf .next/cache
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
"$PIPSH" -f $DIR/venv -v 3.13 -s
PIP_CONFIG_FILE=/dev/null $DIR/venv/bin/pip install -r $DIR/api/requirements.txt || exit 1
# As api/Dockerfile: their fork of pipecat (the submodule of this tag), the community edition, the validator of the scripts
PIPECAT=170a1ac242e29ccf40ff9804c1224230996efe3a
FILE=dograh-pipecat-${PIPECAT}.tar.gz
cd /home/ai/build
WGET https://github.com/dograh-hq/pipecat/archive/${PIPECAT}.tar.gz $FILE
rm -rf $B-pipecat
mkdir $B-pipecat
tar -xzf $FILE -C $B-pipecat --strip-components=1 || exit 1
SETUPTOOLS_SCM_PRETEND_VERSION=1.19.0 PIP_CONFIG_FILE=/dev/null $DIR/venv/bin/pip install --no-cache-dir "$B-pipecat[cartesia,deepgram,openai,elevenlabs,groq,google,azure,sarvam,soundfile,silero,webrtc,speechmatics,openrouter,camb,mcp,inworld,smallest,aws-nova-sonic]" || exit 1
$DIR/venv/bin/pip uninstall -y opencv-python
PIP_CONFIG_FILE=/dev/null $DIR/venv/bin/pip install --no-cache-dir opencv-python-headless || exit 1
rm -rf $B-pipecat
cp -a $DIR/config/community/api/. $DIR/api/
(cd $DIR/api/mcp_server/ts_validator && npm ci --omit=dev) || exit 1
(cd $DIR && venv/bin/python -c "import pipecat.utils.run_context") || exit 1
ln -sfn /disk/admin/modules/dograh/cache $DIR/ui/.next/cache
[ -d $DIR/ui/.next ] || exit 1
