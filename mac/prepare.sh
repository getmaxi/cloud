#!/bin/sh

helper() {
echo "*******************************************************"
echo "Usage for prepare [-h -k -t target]"
echo "h:	Print this usage and exit"
echo "t:	Ssh target for compilation"
exit 0
}

KEEP=
AS="sudo -u $SUDO_USER"
TARGET="alwaysinnovating@vmware"
while getopts hkt: opt; do
	case "$opt" in
		h) helper;;
		t) TARGET=$OPTARG;;
		*) helper;;
	esac
done

if [ "m`id -u`" != "m0" ]; then
	echo "You need to be root"
	exit 1
fi

cd "`dirname "$0"`"
PP=`pwd`
TMP=/tmp/_maxi-compilation
OUT=${PP}/../build/img/maxi-macos-1.0.zip

echo "################################"
echo "Copying files"
echo "################################"
umount ${TMP}/mnt2 ${TMP}/mnt 2>/dev/null
rm -rf --one-file-system ${TMP}
mkdir -p ${TMP}/mnt ${TMP}/mnt2
chmod 777 ${TMP}
VERSION=`jq -r .version ${PP}/../private/modules/_core_.json`
mount -o ro,loop,offset=138412032 ${PP}/../build/img/maxi-arm64-${VERSION}.img ${TMP}/mnt
# Only the kernel and the initramfs of Firecracker are taken: the app works with any version of maxi-arm64
mount -o ro,loop ${TMP}/mnt/fs/img/_os_-${VERSION}.img ${TMP}/mnt2 && cp ${TMP}/mnt2/usr/local/modules/firecracker/Image ${TMP}/mnt2/usr/local/modules/firecracker/initramfs.cpio.gz ${TMP}
umount ${TMP}/mnt2
umount ${TMP}/mnt
rmdir ${TMP}/mnt2 ${TMP}/mnt

echo "################################"
echo "Creating disk and payload"
echo "################################"
rm -f ${TMP}/storage.ext4 ${TMP}/payload.tar.xz
truncate -s 4096M ${TMP}/storage.ext4
mkfs.ext4 -q -F -m 0.5 ${TMP}/storage.ext4 > /dev/null
# Sparse (-S): the 4 GiB of the empty disk take a few kB
tar -C ${TMP} --owner=0 --group=0 -cSJf ${TMP}/payload.tar.xz Image initramfs.cpio.gz storage.ext4
rm -f ${TMP}/storage.ext4
chmod 644 ${TMP}/payload.tar.xz

echo "################################"
echo "Running on ${TARGET}"
echo "################################"
$AS ssh ${TARGET} "rm -rf ${TMP} && mkdir ${TMP}"
$AS scp -q *.swift Info.plist MaxiCloud.entitlements build.sh ${TMP}/payload.tar.xz ${TARGET}:${TMP}/
$AS ssh ${TARGET} "sh ${TMP}/build.sh -a"

echo "################################"
echo "Getting the app"
echo "################################"
rm -f ${OUT}
$AS scp -q ${TARGET}:${TMP}/build/maxi-macos.zip ${OUT}
echo "`basename ${OUT}`: `ls -lah ${OUT} | cut -d ' ' -f 5`"
$AS scp -q ${OUT} ${TARGET}:/tmp

echo "################################"
echo "Updating the Homebrew file"
echo "################################"
APPVERSION=`grep -A1 CFBundleShortVersionString Info.plist | sed -n 's/.*<string>\(.*\)<.*/\1/p'`
SHA256=`sha256sum ${OUT} | cut -d ' ' -f 1`
sed -i -e "s/^  version \".*\"/  version \"${APPVERSION}\"/" -e "s/^  sha256 \".*\"/  sha256 \"${SHA256}\"/" maxi-cloud.rb
grep -E "^  (version|sha256) " maxi-cloud.rb
