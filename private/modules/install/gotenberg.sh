#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The Chromium variant of the image (gotenberg-chromium: HTML, URL and Markdown to PDF, PDF engine pdfcpu built in), without
# the LibreOffice one. Chromium is the one of the image (apt), the fonts and the files of build/ as its Dockerfile, plus
# Inter (local() of the invoice templates of lago)
apt-get -y install chromium fonts-inter fonts-crosextra-carlito fonts-liberation fonts-liberation2 fonts-dejavu fonts-noto-core fonts-noto-color-emoji fonts-urw-base35
cd /home/ai/build
WGET https://github.com/gotenberg/gotenberg/archive/refs/tags/${VERSION}.tar.gz gotenberg-${VERSION}.tar.gz
rm -rf /home/ai/build/$MODULE
mkdir -p /home/ai/build/$MODULE
tar -xzf gotenberg-${VERSION}.tar.gz -C /home/ai/build/$MODULE --strip-components=1 || exit 1
cd /home/ai/build/$MODULE
# go.mod asks for a newer go than Debian's: fetched by the go command
GOTOOLCHAIN=auto CGO_ENABLED=0 go build -o gotenberg -ldflags "-s -w -X 'github.com/gotenberg/gotenberg/v9/cmd.Version=${VERSION#v}'" cmd/gotenberg-chromium/main.go || exit 1

rm -rf $DIR
mkdir -p $DIR/bin $DIR/fonts
cp gotenberg $DIR/bin/
cp -r build/chromium-hyphen-data $DIR/
cp LICENSE $DIR/
# Fonts of the image (bundled TTF, fontconfig aliases and rendering settings), for gotenberg only: FONTCONFIG_FILE of its
# service, the system configuration then these
for F in caladea wine-tahoma comic-relief gelasio; do
	mkdir -p $DIR/fonts/$F
	cp build/fonts/$F/*.ttf $DIR/fonts/$F/
done
cp build/fonts.conf $DIR/fonts/gotenberg.conf
cp build/fonts/aliases.conf $DIR/fonts/aliases.conf
cat > $DIR/fonts/fonts.conf << EOF2
<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
<fontconfig>
	<include>/etc/fonts/fonts.conf</include>
	<dir>$DIR/fonts</dir>
	<include>$DIR/fonts/aliases.conf</include>
	<include>$DIR/fonts/gotenberg.conf</include>
	<cachedir>/disk/admin/modules/gotenberg/fontconfig</cachedir>
</fontconfig>
EOF2
# The managed policies of the image (distrusted CAs) would apply to every chromium of the system: not installed
cd /home/ai/build
rm -rf /home/ai/build/$MODULE gotenberg-${VERSION}.tar.gz
$DIR/bin/gotenberg --help 2>&1 | grep -q -- "--chromium-max-concurrency" || exit 1
