#!/bin/sh

helper() {
echo "*******************************************************"
echo "Usage for build [-a -h]"
echo "a:	Add AMD64 (test)"
echo "h:	Print this usage and exit"
exit 0
}

ARCHS="arm64"
while getopts ah opt; do
	case "$opt" in
		a) ARCHS="arm64 x86_64";;
		h) helper;;
		*) helper;;
	esac
done

if [ "m`id -u`" = "m0" ]; then
	echo "You should not be root"
	exit 1
fi

set -e
cd "$(dirname "$0")"
if [ ! -f payload.tar.xz ]; then
	echo "payload.tar.xz is missing: it is made by prepare.sh, which runs this script"
	exit 1
fi

SIGN=${SIGN:--}
SDK=$(xcrun --sdk macosx --show-sdk-path)
APP=build/MaxiCloud.app
rm -rf build
mkdir -p "$APP/Contents/MacOS" build/tmp

echo "################################"
echo "Compiling"
echo "################################"
# payload.tar.xz (kernel, initramfs, empty disk) is inside the executable: section __payload, read by extract()
for ARCH in $ARCHS; do
	swiftc -O -swift-version 5 -parse-as-library -sdk "$SDK" -target "$ARCH-apple-macos13.0" -Xlinker -sectcreate -Xlinker __DATA -Xlinker __payload -Xlinker payload.tar.xz -o "build/tmp/$ARCH" *.swift
done
lipo -create -output "$APP/Contents/MacOS/MaxiCloud" build/tmp/*
rm -rf build/tmp

echo "################################"
echo "Signing"
echo "################################"
cp Info.plist "$APP/Contents/"
OPTIONS=""
[ "$SIGN" != "-" ] && OPTIONS="--options runtime --timestamp"
codesign --force --sign "$SIGN" $OPTIONS --entitlements MaxiCloud.entitlements "$APP"
codesign --verify --strict "$APP"

echo "################################"
echo "Zipping the app"
echo "################################"
# An app is a folder: zipped to be downloaded, Safari unzips it
ditto -c -k --keepParent "$APP" build/maxi-macos.zip
