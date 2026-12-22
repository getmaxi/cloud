#!/bin/sh

helper() {
echo "*******************************************************"
echo "Usage for macos-zip [-h]"
echo "h:	Print this usage and exit"
exit 0
}

while getopts h opt; do
	case "$opt" in
		h) helper;;
		*) helper;;
	esac
done

if [ "m`id -u`" != "m0" ]; then
	echo "You need to be root"
	exit 0
fi

cd `dirname $0`
PP=`pwd`

echo "################################"
echo "Downloading"
echo "################################"
TMP=/tmp/_macoszip
curl -fsSL -o ${TMP}/vfkit https://github.com/crc-org/vfkit/releases/download/v0.6.4/vfkit-unsigned

echo "################################"
echo "Copying files"
echo "################################"
mkdir -p ${TMP}/a ${TMP}/b
mount -o loop,offset=138412032 ${PP}/../build/img/maxi-full-arm64.img ${TMP}/a
mount -o loop  ${TMP}/a/fs/img/_osfull_.img  ${TMP}/b
cp ${TMP}/b/usr/local/modules/firecracker/Image ${TMP}/b/usr/local/modules/firecracker/initramfs.cpio.gz ${TMP}
umount ${TMP}/b
umount ${TMP}/a
rmdir ${TMP}/a ${TMP}/b

echo "################################"
echo "Creating disk"
echo "################################"
truncate -s 4096M "$TMP/storage.ext4"
mkfs.ext4 -q -F -m 0.5 "$TMP/storage.ext4" > /dev/null

echo "################################"
echo "Zipping the output"
echo "################################"
rm -f ${PP}/../build/img/maxi-macos.zip
cd $TMP
OUT=${PP}/../build/img/maxi-macos.zip
zip -q -9 ${OUT} vfkit Image initramfs.cpio.gz storage.ext4
ls -lah ${OUT}
echo "`basename ${OUT}`: `ls -lah ${OUT} | cut -d ' ' -f 5`"
