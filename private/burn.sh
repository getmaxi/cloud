#!/bin/sh

helper() {
echo "*******************************************************"
echo "Usage for burn [-d disk -f -F -h -r -z]"
echo "d disk:	set /dev/disk[1-2] (sda or mmcblk0p)"
echo "f:	Resize disk and copy modules images"
echo "F:	Use full image"
echo "h:	Print this usage and exit"
echo "r:	Resize disk"
echo "q:	Quick, resize disk and copy modules images but not all"
echo "z:	Force if disk size is not the usual"
exit 0
}

DISK=/dev/sda
FULL=0
COPY_IMG=0
FORCE=0
RESIZE=0
QUICK=0
while getopts d:fFhqrz opt; do
	case "$opt" in
		d) DISK="/dev/${OPTARG}";FORCE=1;;
		f) RESIZE=1;FULL=1;;
		F) FULL=2;;
		h) helper;;
		q) RESIZE=1;FULL=1;QUICK=1;;
		r) RESIZE=1;;
		z) FORCE=1;;
	esac
done
PP=$(realpath "$(dirname "$0")/..")
VERSION=`jq -r .version ${PP}/private/modules/_core_.json`
IMG=${PP}/build/img/maxi$([ $FULL = 2 ] && echo '-full')-arm64-${VERSION}.img
DOWNLOADS=${PP}/build/img/downloads

if [ "m`id -u`" != "m0" ]; then
	echo "You need to be root"
	exit 0
fi
if [ $FORCE = 0 ]; then
	if [ "m`blockdev --getsize64 ${DISK}`" != "m128035676160" ]; then
		echo "Disk doesn't have the usual size. Are you sure? You can force with option -z"
		exit 0
	fi
fi

DATESTART=`date +%s`

umount ${DISK}*
umount ${DISK}*
if [ -b ${DISK}0 ]; then
	OFF=${DISK}0
elif [ ! -b ${DISK} -a ${DISK} = "/dev/mmcblk0p" ]; then
		OFF=/dev/mmcblk0
else
	OFF=${DISK}
fi
echo 3 > /proc/sys/vm/drop_caches
dd if=${IMG} of=${OFF} bs=16M oflag=direct,sync status=progress
sync
umount ${DISK}* || umount ${DISK}*
if [ $FULL = 1 -o $RESIZE = 1 ]; then
	echo "Resizing"
	growpart ${OFF} 2
	sleep 1
	resize2fs ${DISK}2
	#e2fsck -f -p ${DISK}2
	umount ${DISK}* || umount ${DISK}*
fi
if [ $FULL = 1 ]; then
	mount ${DISK}2 /tmp/2
	if [ $QUICK = 1 ]; then
		LIST="limesurvey ollama openwebui searxng stirlingpdf umami"
	else
		LIST=`ls ${DOWNLOADS}/*.img`
		LIST=`printf '%s\n' $LIST | sed 's|.*/||; s/-.*//'`
	fi
	echo "Copying: ${LIST}"
	COUNT=1
	TOTAL=$(echo $LIST | wc -w)
	for MODULE in ${LIST}; do
		printf "\r\033[K${COUNT}/${TOTAL}: ${MODULE}"
		COUNT=$((COUNT + 1))
		NAME=`cd ${DOWNLOADS} && ls ${MODULE}*`
		dd if=${DOWNLOADS}/${NAME} of=/tmp/2/fs/img/${NAME} bs=16M oflag=direct,sync 2> /dev/null
	done
	sync
	umount ${DISK}* || umount ${DISK}*
fi

DATEFINISH=`date +%s`
DELTA=$((DATEFINISH - DATESTART))
echo "Done in $((DELTA / 60))m $((DELTA % 60))s"
