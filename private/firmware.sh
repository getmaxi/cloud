#!/bin/sh

helper() {
echo "*******************************************************"
echo "Usage for firmware [-a -b app -d disk -f -F -G -h -k -l nb -o folder -p -q -Q -r -z]"
echo "a:	Clean all downloads"
echo "b app:	Clean app image in download"
echo "d disk:	set /dev/disk[1-2] (sda or mmcblk0p)"
echo "f:	Create modules images"
echo "F:	Create full image with all modules imgs"
echo "G:	Create full image with everything in _os_"
echo "h:	Print this usage and exit"
echo "k:	Use 16k-page kernel"
echo "l nb:	Set loop number"
echo "o folder:	Use folder for output image"
echo "p:	Do production"
echo "q:	Create full image with a few modules imgs"
echo "Q:	Create qcow2 full image"
echo "r:	Compress to the maximum"
echo "z:	Force if disk size is not the usual"
exit 0
}

DISK=/dev/sda
LOSETUP=/dev/loop5
FINAL=0
CLEAN=0
FORCE=0
COMPRESSION=3
FULL=0
PRODUCTION=0
KERNELPAGE=4
QUICK=0
QCOW=0
FOLDER=
while getopts ab:d:fFGhkl:o:pqQrz opt; do
	case "$opt" in
		a) CLEAN=1;;
		b) CLEAN=${OPTARG};;
		d) DISK="/dev/${OPTARG}";;
		f) FULL=1;;
		F) FULL=2;;
		G) FULL=3;;
		h) helper;;
		k) KERNELPAGE=16;;
		l) LOSETUP=/dev/loop${OPTARG};;
		o) FOLDER=${OPTARG};;
		p) PRODUCTION=1;;
		q) FULL=2;QUICK=1;;
		Q) QCOW=1;;
		r) COMPRESSION=22;;
		z) FORCE=1;;
	esac
done

if [ "m`id -u`" != "m0" ]; then
	echo "You need to be root"
	exit 0
fi

DATESTART=`date +%s`
PP=$(realpath "$(dirname "$0")/..")
IMG=${PP}/build/img
if [ -n "${FOLDER}" ]; then
	case "$FOLDER" in
		/*) IMG="${FOLDER}";;
		*) IMG="`pwd`/${FOLDER}";;
	esac
fi
DOWNLOADS=${IMG}/downloads
ROOTBOOT=/tmp/1
ROOTFS=/tmp/2
ROOTLOOP=/tmp/3
VERSION=`jq -r .version ${PP}/private/modules/_core_.json`

mkdir -p ${IMG}
if [ $FULL -gt 1 ]; then
	rm -f ${IMG}/maxi-full-arm64-$VERSION.img
elif [ $FULL = 0 ]; then
	rm -f ${IMG}/maxi-arm64-$VERSION.img
fi
mkdir -p ${DOWNLOADS}
if [ "$CLEAN" = "1" ]; then
	rm -rf ${DOWNLOADS}
elif [ "$CLEAN" != "0" ]; then
	rm -f ${DOWNLOADS}/*${CLEAN}*
fi
mkdir -p ${DOWNLOADS}

build() {
	umount ${DISK}* || umount ${DISK}*
	if [ ! -b ${DISK}1 ]; then
		echo "No /dev${DISK}1..."
		exit 0
	fi
	if [ $FORCE = 0 -a "m`blockdev --getsize64 ${DISK}`" != "m1024209543168" ]; then
		echo "Disk doesn't have the usual size. Are you sure? You can force with option -z"
		exit 0
	fi

	rm -f ${IMG}/partition1.zip
	mount ${DISK}1 ${ROOTBOOT}
	cd ${ROOTBOOT}
	zip -q -r ${IMG}/partition1.zip ./bcm2712-rpi-5-b.dtb ./bcm2712-rpi-cm5-cm5io.dtb ./cmdline.txt ./config.txt ./kernel_2712.img ./kernel8va48.img ./overlays/overlay_map.dtb ./overlays/bcm2712d0.dtbo ./overlays/dwc2.dtbo ./overlays/dongle.dtbo ./overlays/st7735s.dtbo ./overlays/buttons.dtbo ./overlays/leds.dtbo ./overlays/uart0-pi5.dtbo ./overlays/uart2-pi5.dtbo ./Image ./mydonglecd.dtb
	cd ${PP}
	umount ${ROOTBOOT}

	mount ${DISK}2 ${ROOTFS}
	if [ ! -f ${PP}/client/src/assets/modulesmeta.json -o $(find ${PP}/private/modules -type f -printf '%T@ %p\n' | sort -n | tail -1 | cut -d " " -f2-) -nt ${PP}/client/src/assets/modulesmeta.json -o ${PP}/private/modules-update.php -nt ${PP}/client/src/assets/modulesmeta.json ]; then
		php ${PP}/private/modules-update.php
	else
		echo "Nothing to update for modules"
	fi
	${PP}/auth/prepare.sh -c
	rm -rf ${ROOTFS}/usr/local/modules/_core_/reset
	cp -a ${PP}/private/modules/reset ${ROOTFS}/usr/local/modules/_core_/
	cp ${PP}/private/modules/services/* ${ROOTFS}/etc/systemd/system/
	cp ${PP}/rootfs/usr/local/modules/_core_/*.* ${ROOTFS}/usr/local/modules/_core_/
	cp ${PP}/rootfs/usr/local/modules/_core_/ai/*.* ${ROOTFS}/usr/local/modules/_core_/ai/
	cp ${PP}/rootfs/usr/local/modules/apache2/pages/*.* ${ROOTFS}/usr/local/modules/apache2/pages/
	if [ ! -f ${ROOTFS}/usr/local/modules/_core_/app -o $(find ${PP}/app -type f -printf '%T@ %p\n' | sort -n | tail -1 | cut -d " " -f2-) -nt ${ROOTFS}/usr/local/modules/_core_/app ]; then
		rm -rf ${ROOTFS}/home/ai/app
		cp -a ${PP}/app ${ROOTFS}/home/ai/
		chroot ${ROOTFS} sh -c 'cd /home/ai/app && make clean && make'
	else
		echo "Nothing to update for app"
	fi
	if [ ! -f ${ROOTFS}/usr/local/modules/apache2/mod_app_ip.so -o $(find ${PP}/moduleIpApache2 -type f -printf '%T@ %p\n' | sort -n | tail -1 | cut -d " " -f2-) -nt ${ROOTFS}/usr/local/modules/apache2/mod_app_ip.so ]; then
		rm -rf ${ROOTFS}/home/ai/moduleIpApache2
		cp -a ${PP}/moduleIpApache2 ${ROOTFS}/home/ai/
		chroot ${ROOTFS} sh -c 'cd /home/ai/moduleIpApache2 && make clean && make'
	else
		echo "Nothing to update for moduleIpApache2"
	fi
	if [ ! -f ${ROOTFS}/usr/local/modules/pam/pam_app.so -o $(find ${PP}/pam -type f -printf '%T@ %p\n' | sort -n | tail -1 | cut -d " " -f2-) -nt ${ROOTFS}/usr/local/modules/pam/pam_app.so ]; then
		rm -rf ${ROOTFS}/home/ai/pam
		cp -a ${PP}/pam ${ROOTFS}/home/ai/
		chroot ${ROOTFS} sh -c 'cd /home/ai/pam && make clean && make'
	else
		echo "Nothing to update for pam"
	fi
	cp /etc/resolv.conf ${ROOTFS}/etc/resolv.conf
	if [ ! -d ${ROOTFS}/usr/local/modules/betterauth -o $(find ${PP}/auth/src/ -type f -printf '%T@ %p\n' | sort -n | tail -1 | cut -d " " -f2-) -nt ${ROOTFS}/usr/local/modules/betterauth ]; then
		echo "Updating auth"
		rm -rf ${ROOTFS}/home/ai/auth
		cp -a ${PP}/auth ${ROOTFS}/home/ai/
		chroot ${ROOTFS} sh -c 'cd /home/ai/auth && ./prepare.sh -i'
	else
		echo "Nothing to update for auth"
	fi
	if [ ! -d ${ROOTFS}/usr/local/modules/_core_/web -o $(find ${PP}/client/src/ -type f -printf '%T@ %p\n' | sort -n | tail -1 | cut -d " " -f2-) -nt ${ROOTFS}/usr/local/modules/_core_/web ]; then
		echo "Updating web"
		rm -rf ${PP}/client/web
		cd ${PP}/client
		ionic --prod build
		rm -rf ${ROOTFS}/usr/local/modules/_core_/web
		cp -a ${PP}/client/web ${ROOTFS}/usr/local/modules/_core_
		rm -rf ${PP}/client/web
	else
		echo "Nothing to update for client"
	fi
	if [ ! -f ${ROOTFS}/usr/local/modules/apache2/mod_app.so -o $(find ${PP}/moduleApache2 -type f -printf '%T@ %p\n' | sort -n | tail -1 | cut -d " " -f2-) -nt ${ROOTFS}/usr/local/modules/apache2/mod_app.so ]; then
		rm -rf ${ROOTFS}/home/ai/moduleApache2
		cp -a ${PP}/moduleApache2 ${ROOTFS}/home/ai/
		chroot ${ROOTFS} sh -c 'cd /home/ai/moduleApache2 && make clean && make'
	else
		echo "Nothing to update for moduleApache2"
	fi
	if [ ! -d ${ROOTFS}/usr/local/modules/apache2/web -o $(find ${PP}/login/src/ -type f -printf '%T@ %p\n' | sort -n | tail -1 | cut -d " " -f2-) -nt ${ROOTFS}/usr/local/modules/apache2/web ]; then
		echo "Updating login"
		rm -rf ${PP}/login/web
		cd ${PP}/login
		ionic --prod build
		rm -rf ${ROOTFS}/usr/local/modules/apache2/web
		cp -a ${PP}/login/web ${ROOTFS}/usr/local/modules/apache2
		rm -rf ${PP}/login/web
	else
		echo "Nothing to update for login"
	fi
	# Clean-up in case the disk is not cleaned
	echo "{}" > ${ROOTFS}/disk/admin/modules/_config_/_core_.json
	echo "{}" > ${ROOTFS}/disk/admin/modules/_config_/_modules_.json
	rm -rf ${ROOTFS}/disk/admin/modules/apache2
	rm -rf ${ROOTFS}/disk/admin/modules/docker
	rm -f ${ROOTFS}/disk/admin/modules/letsencrypt/*.pem
	rm -f ${ROOTFS}/disk/admin/modules/betterauth/secret.txt ${ROOTFS}/disk/admin/modules/betterauth/jwk-pub.pem ${ROOTFS}/disk/admin/modules/betterauth/app.sock
	chroot ${ROOTFS} sqlite3 /disk/admin/modules/betterauth/database.sqlite "DELETE FROM jwks; VACUUM;"
	rm -rf ${ROOTFS}/home/admin.default
	cp -a ${ROOTFS}/disk/admin ${ROOTFS}/home/admin.default
	umount ${ROOTFS}
	umount ${DISK}* || umount ${DISK}*
}

create_os() {
	mount ${DISK}2 ${ROOTFS}
	grep -v -e '^#' -e '^$' ${PP}/private/squashfs-exclude.txt > /tmp/squashfs-exclude.txt
	if [ $PRODUCTION = 1 ]; then
		:
#		sed -i -e 's|ai:[^:]*:|ai:*:|' ${ROOTFS}/etc/shadow
#		sed -i -e 's|ai:[^:]*:|ai:*:|' ${ROOTFS}/etc/shadow-
	else
		sed -i -e '/etc\/netplan\//d' /tmp/squashfs-exclude.txt
	fi
	LIST=""
	if [ $FULL != 3 ]; then
		LIST=`jq -r '[to_entries[] | select(.value | has("separateSquashfs")) | .key] | join(" ")' ${ROOTFS}/usr/local/modules/_core_/web/assets/modulesdefault.json`
	fi
	echo "Excluding: ${LIST}"
	for MODULE in ${LIST}; do
		# Its folder stays, empty: without it Apache2 refuses the first visit before error.php can mount the image
		printf 'usr/local/modules/%s/*\nusr/local/modules/%s/.*\n' ${MODULE} ${MODULE} >> /tmp/squashfs-exclude.txt
	done
	sed -i -e 's|#LABEL=rootfs  /disk|LABEL=rootfs  /disk|' ${ROOTFS}/etc/fstab
	echo "######## WARNING ########"
	echo "${ROOTFS}/etc/fstab has been modified. It will be reverted once squashfs is finished"
	cd ${ROOTFS}
	DATESTARTS=`date +%s`
	#FULL is never 2 in this function
	mksquashfs . ${ROOTLOOP}/fs/img/_os_-${VERSION}.img -comp zstd -Xcompression-level $COMPRESSION -b 256K -small-readers 32 -block-readers 16 -noappend -wildcards -ef /tmp/squashfs-exclude.txt
	sed -i -e 's|LABEL=rootfs  /disk|#LABEL=rootfs  /disk|' ${ROOTFS}/etc/fstab
	rm -f /tmp/squashfs-exclude.txt
	DATEFINISHS=`date +%s`
	DELTAS=$((DATEFINISHS - DATESTARTS))
	echo "Squashfs done in $((DELTAS / 60))m $((DELTAS % 60))s"
	cd ${PP}
	umount ${ROOTFS}
	umount ${DISK}* || umount ${DISK}*
}

create_modules() {
	mount ${DISK}2 ${ROOTFS}
	DATESTARTS=`date +%s`
	LIST=`jq -r '[to_entries[] | select(.value | has("separateSquashfs")) | .key] | join(" ")' ${ROOTFS}/usr/local/modules/_core_/web/assets/modulesdefault.json`
	for MODULE in ${LIST}; do
		NAME=${MODULE}-$(jq -r --arg m ${MODULE} '.[$m].version' ${ROOTFS}/usr/local/modules/_core_/web/assets/modulesmeta.json)
		#Remove older versions of modules images
		for F in ${DOWNLOADS}/${MODULE}-*.img; do
			[ -f "$F" ] && [ "$F" != ${DOWNLOADS}/${NAME}.img ] && rm -f "$F"
		done
		if [ ! -f ${DOWNLOADS}/${NAME}.img ] || [ ${ROOTFS}/usr/local/modules/${MODULE} -nt ${DOWNLOADS}/${NAME}.img ]; then
			mkdir -p /tmp/_stage/usr/local/modules/${MODULE}
			mount --bind ${ROOTFS}/usr/local/modules/${MODULE} /tmp/_stage/usr/local/modules/${MODULE}
			mksquashfs /tmp/_stage ${DOWNLOADS}/${NAME}.img -comp zstd -Xcompression-level $COMPRESSION -b 256K -small-readers 32 -block-readers 16 -noappend
			umount /tmp/_stage/usr/local/modules/${MODULE}
			rmdir /tmp/_stage/usr/local/modules/${MODULE}
		fi
	done
	DATEFINISHS=`date +%s`
	DELTAS=$((DATEFINISHS - DATESTARTS))
	echo "Squashfs files of modules done in $((DELTAS / 60))m $((DELTAS % 60))s"
	umount ${ROOTFS}
	umount ${DISK}* || umount ${DISK}*
	echo "################################"
	echo "Downloads: `du -sh ${DOWNLOADS} | cut -f 1`"
	echo "################################"
}

image() {
	if [ $FULL -gt 1 -a $QUICK = 0 ]; then
		SIZE=$((60 * 1024 * 1024 * 1024))
	else
		SIZE=$((15 * 1024 * 1024 * 1024))
	fi
	IMGF=${IMG}/maxi$([ $FULL -gt 1 ] && echo '-full')-arm64-$VERSION.img
	echo "Max img size: $((SIZE / 1024 / 1024 / 1024)) GiB"
	truncate -s $SIZE ${IMGF}
	dd if=${IMG}/sdcard-bootdelay1-m-s of=${IMGF} bs=$((1024 * 1024)) conv=notrunc
	losetup --show ${LOSETUP} ${IMGF}
	sfdisk -f ${LOSETUP} << EOF
8192,262144,c
270336,
EOF
	echo -n '\061' | dd of=${IMGF} bs=1 seek=25599 conv=notrunc
	sync
	partprobe ${LOSETUP}
	sync
	losetup -d ${LOSETUP}
	sync
	losetup --partscan --show --direct-io=on ${LOSETUP} ${IMGF}
	if [ $? != 0 ]; then
		echo "ERROR losetup"
		exit 1
	fi
	mkfs.fat -F 32 ${LOSETUP}p1
	fatlabel ${LOSETUP}p1 bootfs
	mkfs.ext4 -m 0.5 -E lazy_itable_init=0,lazy_journal_init=0 ${LOSETUP}p2
	e2label ${LOSETUP}p2 rootfs
	umount ${LOSETUP}* || umount ${LOSETUP}*
	mount ${LOSETUP}p1 ${ROOTBOOT}
	unzip -q -d ${ROOTBOOT}/ ${IMG}/partition1.zip
	cp ${IMG}/initramfs_2712 ${ROOTBOOT}
	cp ${IMG}/initramfs8va48 ${ROOTBOOT}
	if [ $KERNELPAGE = 16 ]; then
		sed -i -e "s/^kernel=/#kernel=/" ${ROOTBOOT}/config.txt
		sed -i -e "s/^initramfs /#initramfs/" ${ROOTBOOT}/config.txt
	fi
	#UEFI boot (cloud), ignored by the Pi: BOOTAA64.EFI is systemd-bootaa64.efi of the Debian package systemd-boot-efi
	mkdir -p ${ROOTBOOT}/EFI/BOOT ${ROOTBOOT}/loader/entries
	cp ${IMG}/BOOTAA64.EFI ${ROOTBOOT}/EFI/BOOT/
	printf 'default maxi.conf\ntimeout 0\n' > ${ROOTBOOT}/loader/loader.conf
	cat > ${ROOTBOOT}/loader/entries/maxi.conf << EOF
title mAxI
linux /kernel8va48.img
initrd /initramfs8va48
options root=LABEL=rootfs rootfstype=ext4 fsck.repair=yes rootwait console=tty0 console=ttyAMA0 net.ifnames=0
EOF
	mount ${LOSETUP}p2 ${ROOTLOOP}
	mkdir -p ${ROOTLOOP}/fs/upper/ ${ROOTLOOP}/fs/lower/ ${ROOTLOOP}/fs/overlay/ ${ROOTLOOP}/fs/work/ ${ROOTLOOP}/fs/img/
	if [ $FULL = 2 ]; then
		mkdir -p /tmp/_mnt_img
		mount -o loop,offset=138412032 ${IMG}/maxi-arm64-${VERSION}.img /tmp/_mnt_img
		echo "Copying _os_"
		dd if=/tmp/_mnt_img/fs/img/_os_-${VERSION}.img of=${ROOTLOOP}/fs/img/_os_-${VERSION}.img bs=16M oflag=direct,sync
		mount -o loop /tmp/_mnt_img/fs/img/_os_-${VERSION}.img ${ROOTFS}
		LIST=`jq -r '[to_entries[] | select(.value | has("separateSquashfs")) | .key] | join(" ")' ${ROOTFS}/usr/local/modules/_core_/web/assets/modulesdefault.json`
		if [ $QUICK = 1 ]; then
			LIST="limesurvey ollama openwebui searxng stirlingpdf umami"
		fi
		echo "Copying: ${LIST}"
		COUNT=1
		TOTAL=$(echo $LIST | wc -w)
		for MODULE in ${LIST}; do
			printf "\r\033[K${COUNT}/${TOTAL}: ${MODULE}"
			COUNT=$((COUNT + 1))
			NAME=${MODULE}-$(jq -r --arg m ${MODULE} '.[$m].version' ${ROOTFS}/usr/local/modules/_core_/web/assets/modulesmeta.json)
			dd if=${DOWNLOADS}/${NAME}.img of=${ROOTLOOP}/fs/img/${NAME}.img bs=16M oflag=direct,sync 2> /dev/null
		done;
		echo
		umount ${ROOTFS}
		umount  /tmp/_mnt_img
		rmdir /tmp/_mnt_img
	else
		create_os
	fi
	umount ${ROOTBOOT}
	umount ${ROOTLOOP}
	umount ${LOSETUP}* || umount ${LOSETUP}*
	#Resize until small (free blocks < 5120, free space < 20 MiB)
	while :; do
		BC=$(dumpe2fs -h ${LOSETUP}p2 2>/dev/null | awk -F: '/^Block count/ {print $2 + 0}')
		FB=$(dumpe2fs -h ${LOSETUP}p2 2>/dev/null | awk -F: '/^Free blocks/ {print $2 + 0}')
		TARGET=$((BC - FB + 4096))
		[ $FB -lt 5120 ] && break
		resize2fs -f ${LOSETUP}p2 ${TARGET}
	done
	#Resize aligned to 4M
	BC=$(dumpe2fs -h ${LOSETUP}p2 2>/dev/null | awk -F: '/^Block count/ {print $2 + 0}')
	FSMB=$(((BC * 4096 + 4194303) / 4194304 * 4))
	resize2fs ${LOSETUP}p2 ${FSMB}M
	#check partition2
	e2fsck -f -p ${LOSETUP}p2
	mount ${LOSETUP}p2 ${ROOTLOOP}
	rm -rf ${ROOTLOOP}/lost+found
	umount ${LOSETUP}* || umount ${LOSETUP}*
	echo ",$((FSMB * 2048))" | sfdisk -f -N 2 ${LOSETUP}
	sync
	losetup -d ${LOSETUP}
	truncate -s $(((4 + 128 + FSMB) * 1024 * 1024)) ${IMGF}
	echo "################################"
	echo "`basename ${IMGF}` (full: $FULL, compression: ${COMPRESSION}): `ls -lah ${IMGF} | cut -d ' ' -f 5` (`du -sm ${IMGF} | cut -f 1`/`du -sbm ${IMGF} | cut -f 1` MiB)"
	echo "################################"
}

list() {
	OFFSET=138412032
	TXT=${IMG}/maxi-full-arm64-${VERSION}.txt
	rm -f ${TXT} ${TXT}.new
	debugfs -R "ls -l /fs/img" "${IMGF}?offset=${OFFSET}" 2>/dev/null | awk '$NF ~ /.img$/ {print $NF, $6}' | sort > ${TXT}.files
	while read -r F SIZE; do
		SHA256=$(debugfs -R "cat /fs/img/${F}" "${IMGF}?offset=${OFFSET}" 2>/dev/null < /dev/null | sha256sum | cut -d ' ' -f 1)
		#Leaf extents only (level = depth). %.0f: mawk cannot print big integers otherwise
        debugfs -R "ex /fs/img/${F}" "${IMGF}?offset=${OFFSET}" 2>/dev/null < /dev/null | awk -F '[ /-]+' -v name="${F}" -v sha256="${SHA256}" -v size=${SIZE} -v offset=${OFFSET} '
            function flush() { if (len) printf " %.0f:%.0f", start, len }
            BEGIN { printf "%s %s", name, sha256 }
			$1 == "" && $2 == $3 {
				if ($6 * 4096 != done || $11 != "") exit bad = 1
				s = offset + $8 * 4096
				n = $10 * 4096
				if (done + n > size) n = size - done
				if (len && s == start + len) len += n
				else { flush(); start = s; len = n }
				done += n
			}
			END { flush(); print ""; exit bad || !size || done != size }' >> ${TXT}.new || { echo "ERROR extents of ${F}"; exit 1; }
	done < ${TXT}.files
	rm -f ${TXT}.files
	mv ${TXT}.new ${TXT}
}

if [ $FULL = 0 -o $FULL = 3 ]; then
	build
fi
if [ $FULL = 1 ]; then
	create_modules
else
	image
fi
if [ $FULL = 2 ]; then
	list
fi
if [ $QCOW = 1 ]; then
	qemu-img convert -p -f raw -O qcow2 ${IMGF} ${IMGF%.img}.qcow2
fi

DATEFINISH=`date +%s`
DELTA=$((DATEFINISH - DATESTART))
echo "Done in $((DELTA / 60))m $((DELTA % 60))s"
