#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# As docker/main/Dockerfile, natively in $DIR: nginx with the vod module, go2rtc, the ffmpeg of the project, the CPU models,
# the python 3.11 venv (tflite, openvino, onnx) and the web UI. Not here: hailo, coral, sqlite built for python (semantic search)
GO2RTC=v1.9.13
NGINX=1.30.7
VOD=v1.11.3
MISC=v0.33
NDK=v0.3.3
apt-get -y install build-essential libpcre2-dev zlib1g-dev libssl-dev libxml2-dev libgl1 libusb-1.0-0
B=/home/ai/build/$MODULE
FILE=frigate-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/blakeblackshear/frigate/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
(cd web && npm ci && NODE_OPTIONS=--max-old-space-size=6144 npm run build) || exit 1
rm -rf $DIR
mkdir -p $DIR/bin $DIR/ffmpeg/7.0 $DIR/models
cp -a frigate migrations labelmap.txt audio-labelmap.txt $DIR/ || exit 1
sed -i 's#"/usr/local/lib/vec0"#"/opt/frigate/venv/lib/python3.11/site-packages/sqlite_vec/vec0"#' $DIR/frigate/db/sqlitevecq.py
grep -q "sqlite_vec/vec0" $DIR/frigate/db/sqlitevecq.py || exit 1
# Made by its Makefile
echo "VERSION = \"${VERSION#v}\"" > $DIR/frigate/version.py
cp -a web/dist $DIR/web
# The nginx, go2rtc and frigate settings of the image, for the reset
cp -a docker/main/rootfs $DIR/rootfs.docker
cd /home/ai/build
FILE=go2rtc_linux_arm64-${GO2RTC}
WGET https://github.com/AlexxIT/go2rtc/releases/download/${GO2RTC}/go2rtc_linux_arm64 $FILE
install -m 755 $FILE $DIR/bin/go2rtc || exit 1
FILE=ffmpeg-n7.0.2-18-g3e6cec1286-linuxarm64-gpl-7.0.tar.xz
WGET https://github.com/NickM-27/FFmpeg-Builds/releases/download/autobuild-2024-09-19-12-51/$FILE
tar -xf $FILE -C $DIR/ffmpeg/7.0 --strip-components=1 arm64/bin/ffmpeg arm64/bin/ffprobe || exit 1
for M in cpu_model:ssdlite_mobiledet_coco_qat_postprocess edgetpu_model:ssdlite_mobiledet_coco_qat_postprocess_edgetpu; do
	WGET https://github.com/google-coral/test_data/raw/release-frogfish/${M#*:}.tflite
	cp -L ${M#*:}.tflite $DIR/models/${M%%:*}.tflite || exit 1
done
# nginx, as docker/main/build_nginx.sh with its two changes of the vod module
WGET https://nginx.org/download/nginx-${NGINX}.tar.gz
WGET https://github.com/dio-az/nginx-vod-module/archive/refs/tags/${VOD}.tar.gz nginx-vod-module-${VOD}.tar.gz
WGET https://github.com/vision5/ngx_devel_kit/archive/refs/tags/${NDK}.tar.gz ngx_devel_kit-${NDK}.tar.gz
WGET https://github.com/openresty/set-misc-nginx-module/archive/refs/tags/${MISC}.tar.gz set-misc-nginx-module-${MISC}.tar.gz
mkdir $B/nginx $B/vod $B/ndk $B/misc
tar -xzf nginx-${NGINX}.tar.gz -C $B/nginx --strip-components=1 || exit 1
tar -xzf nginx-vod-module-${VOD}.tar.gz -C $B/vod --strip-components=1 || exit 1
tar -xzf ngx_devel_kit-${NDK}.tar.gz -C $B/ndk --strip-components=1 || exit 1
tar -xzf set-misc-nginx-module-${MISC}.tar.gz -C $B/misc --strip-components=1 || exit 1
sed -i 's/MAX_CLIPS (128)/MAX_CLIPS (1080)/' $B/vod/vod/media_set.h
sed -i '/^avc_hevc_parser_rbsp_trailing_bits/a\	return TRUE;' $B/vod/vod/avc_hevc_parser.c
cd $B/nginx
./configure --prefix=$DIR/nginx --with-file-aio --with-http_sub_module --with-http_ssl_module --with-http_v2_module \
	--with-http_auth_request_module --with-http_realip_module --with-threads \
	--add-module=../ndk --add-module=../misc --add-module=../vod --with-cc-opt="-O3 -Wno-error" > /dev/null || exit 1
make -j 4 > /dev/null && make install > /dev/null || exit 1
"$PIPSH" -f $DIR/venv -v 3.11 -s
export PIP_CONFIG_FILE=/dev/null TMPDIR=/home/ai/build/tmp
mkdir -p $TMPDIR
$DIR/venv/bin/pip install "setuptools<81" wheel || exit 1
$DIR/venv/bin/pip install -r $B/docker/main/requirements-wheels.txt sqlite-vec || exit 1
[ -f $DIR/web/index.html ] && [ -x $DIR/nginx/sbin/nginx ] || exit 1
