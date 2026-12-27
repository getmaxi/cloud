#!/bin/sh

if [ "m`id -u`" != "m0" ]; then
	echo "You need to be root"
	exit 0
fi

MODULES=/usr/local/modules/_core_/web/assets/modulesdefault.json
META=/usr/local/modules/_core_/web/assets/modulesmeta.json
IMG=/disk/fs/img
OVERLAY=/disk/fs/overlay
URL=https://downloads.maxi.cloud/apps-imgs

helper() {
echo "*******************************************************"
echo "Usage for img [-h -d module -m module -s module -u module]"
echo "Images of the separateSquashfs modules: /disk/fs/img/<module>-<version>.img"
echo "d:	Download the image of the module if missing, then mount it"
echo "h:	Print this usage and exit"
echo "m:	Mount the image of the module if it is on the disk (by its wake or its reset, none is mounted at boot)"
echo "s:	Print the size of the image of the module to download (size <bytes>)"
echo "u:	Unmount the image of the module (stopped when idle), its overlay kept"
exit 0
}

# name module: <module>-<version>, the image name (version of modulesmeta.json, file-name safe: checked by modules-update.php)
name() {
	echo "$1-$(jq -r --arg m "$1" '.[$m].version // empty' "$META")"
}

# mountOne module: the image holds usr/local/modules/<module> (the layout the containers stack over _os_-<version>.img). That folder is the
# lower layer of an overlay on /usr/local/modules/<module>, writable like the rest of the OS; upper and work in
# /disk/fs/overlay/<name> (one per version, emptied by reset.overlay in the initramfs)
mountOne() {
	N=$(name "$1")
	[ -f "$IMG/$N.img" ] || return 1
	# Two wakes at once can need the same module (dependency)
	exec 9> /run/img.lock
	flock 9
	O=$OVERLAY/$N
	mkdir -p "$O/lower" "$O/upper" "$O/work" "/usr/local/modules/$1"
	mountpoint -q "$O/lower" || mount -t squashfs -o loop,ro "$IMG/$N.img" "$O/lower" || return 1
	mountpoint -q "/usr/local/modules/$1" || mount -t overlay -o "lowerdir=$O/lower/usr/local/modules/$1,upperdir=$O/upper,workdir=$O/work" none "/usr/local/modules/$1"
}

# unmountOne module: still used (a shell in its folder), it stays mounted
unmountOne() {
	exec 9> /run/img.lock
	flock 9
	mountpoint -q "/usr/local/modules/$1" || return 0
	umount "/usr/local/modules/$1" 2> /dev/null && umount "$OVERLAY/$(name "$1")/lower"
}

# remoteSize name: Content-Length of the image on maxi.cloud, empty when not reachable
remoteSize() {
	curl -fsSIL -m 30 "$URL/$1.img" | tr -d "\r" | awk 'tolower($1) == "content-length:" { s = $2 } END { print s }'
}

# fail message: the last line of the output, shown by error.php
fail() {
	echo "$1"
	exit 1
}

ACTION="nothing"
while getopts hdmsu opt; do
	case "$opt" in
		h) helper;;
		d) ACTION="download";;
		m) ACTION="mount";;
		s) ACTION="size";;
		u) ACTION="unmount";;
	esac
done
shift $((OPTIND -1))
MODULE=$1
case "$MODULE" in *[!a-z0-9_]*) echo "Bad module"; exit 1;; esac
[ -n "$MODULE" ] || helper
if [ $ACTION = "mount" ]; then
	mountOne "$MODULE"
	exit
fi
if [ $ACTION = "unmount" ]; then
	unmountOne "$MODULE"
	exit
fi

if [ $ACTION = "download" ] || [ $ACTION = "size" ]; then
	[ "$(jq -r --arg m "$MODULE" '.[$m].separateSquashfs == true' $MODULES)" = "true" ] || { echo "$MODULE has no image"; exit 1; }
fi

# Asked by the app before a reset whose image is missing, for its download question
if [ $ACTION = "size" ]; then
	SIZE=$(remoteSize "$(name "$MODULE")")
	[ -n "$SIZE" ] || fail "Cannot reach $URL"
	echo "size $SIZE"
	exit 0
fi

if [ $ACTION = "download" ]; then
	N=$(name "$MODULE")
	# Started and stopped by better-auth (one per module) while an error.php page follows it
	if [ ! -f "$IMG/$N.img" ]; then
		SUM=$(curl -fsSL -m 30 "$URL/$N.img.sha256" | cut -d " " -f 1)
		SIZE=$(remoteSize "$N")
		[ -n "$SUM" ] && [ -n "$SIZE" ] || fail "Cannot reach $URL/$N.img"
		PART=$(stat -c %s "$IMG/$N.img.part" 2> /dev/null || echo 0)
		[ $(($(df -B1 --output=avail "$IMG" | tail -n 1) + PART)) -gt "$SIZE" ] || fail "Not enough space on the disk"
		# Read by better-auth for the progress bar, the bytes so far are the size of the .part
		echo "size $SIZE"
		if [ "$PART" -lt "$SIZE" ]; then
			# In the background so that a TERM (last page closed for 10 s) stops curl too; -C -: resumed by the next download
			CURL=""
			trap 'kill "$CURL" 2> /dev/null; exit 1' TERM INT HUP
			curl -fsSL -C - -o "$IMG/$N.img.part" "$URL/$N.img" &
			CURL=$!
			wait "$CURL" || fail "Download interrupted"
			trap - TERM INT HUP
		fi
		if [ "$(sha256sum "$IMG/$N.img.part" | cut -d " " -f 1)" != "$SUM" ]; then
			rm -f "$IMG/$N.img.part"
			fail "Corrupted download"
		fi
		mv "$IMG/$N.img.part" "$IMG/$N.img"
	fi
	# The images and overlays of the other versions of the module (never mounted: mountOne mounts the version of the json)
	for F in "$IMG/$MODULE"-*.img "$IMG/$MODULE"-*.img.part; do
		[ -f "$F" ] && [ "$F" != "$IMG/$N.img" ] && rm -f "$F"
	done
	for F in "$OVERLAY/$MODULE"-*; do
		[ -d "$F" ] && [ "$F" != "$OVERLAY/$N" ] && ! mountpoint -q "$F/lower" && rm -rf "$F"
	done
	mountOne "$MODULE" || fail "Cannot mount $IMG/$N.img"
	# If their start failed without the image: clear the start limit before the wake starts them
	for SV in $(jq -r --arg m "$MODULE" '.[$m].services // [] | .[]' $MODULES); do
		systemctl reset-failed "$SV.service" 2> /dev/null
	done
	exit 0
fi

helper
