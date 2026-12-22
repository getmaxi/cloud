#!/bin/sh
# maxi.cloud on macOS (Apple silicon)
# All files are in /usr/local/maxi unless option -d

DIR=/usr/local/maxi
ZIP_URL=https://downloads.maxi.cloud/maxi-macos.zip
IMG_URL=https://releases.maxi.cloud/_osfull_.img
VM_MAC=02:fc:00:00:01:01
POWEROFF=""
TEST=""
YES=""

helper() {
echo "*******************************************************"
echo "Usage for macos [-d dir -h -p -t -y]"
echo "d dir:	Folder of the VM (default $DIR)"
echo "h:	Print this usage and exit"
echo "p:	Power off the VM properly"
echo "y:	Yes: skip any confirmation"
exit 0
}

while getopts d:hpty opt; do
	case "$opt" in
		d) DIR=$OPTARG;;
		h) helper;;
		p) POWEROFF=1;;
		t) TEST=1;;
		y) YES=1;;
		*) helper;;
	esac
done

fail() {
	echo "Error: $1"
	exit 1
}

# vfkit splits its options on commas
case "$DIR" in /*) ;; *) fail "the folder must be an absolute path";; esac
case "$DIR" in *[,\ \"]*) fail "no comma, space or quote in the folder";; esac

# QR code of $1 (byte mode, ECC L, version 1 to 4), same look as /etc/issue. Plain awk: the one of macOS has no
# bitwise operator, and macOS has no qrencode
qrShow() {
	LC_ALL=C awk -v TEXT="$1" '
function gfXor(a, b,   r, p) {
	r = 0
	p = 1
	while (a > 0 || b > 0) {
		if (a % 2 != b % 2)
			r += p
		a = int(a / 2)
		b = int(b / 2)
		p *= 2
	}
	return r
}

function bit(v, i) {
	return int(v / POW[i]) % 2
}

function gfMul(a, b) {
	if (a == 0 || b == 0)
		return 0
	return EXP[(LOG[a] + LOG[b]) % 255]
}

function put(r, c, v) {
	M[r, c] = v
	F[r, c] = 1
}

function finder(r0, c0,   r, c, d) {
	for (r = -1; r <= 7; r++)
		for (c = -1; c <= 7; c++) {
			if (r0 + r < 0 || r0 + r >= N || c0 + c < 0 || c0 + c >= N)
				continue
			d = (r < 0 || r > 6 || c < 0 || c > 6) ? 0 : (r == 0 || r == 6 || c == 0 || c == 6 || (r >= 2 && r <= 4 && c >= 2 && c <= 4))
			put(r0 + r, c0 + c, d)
		}
}

BEGIN {
	POW[0] = 1
	for (i = 1; i < 16; i++)
		POW[i] = POW[i - 1] * 2
	split("19 34 55 80", DATA)
	split("7 10 15 20", ECN)
	for (i = 0; i < 256; i++)
		ORD[sprintf("%c", i)] = i
	LEN = length(TEXT)
	for (V = 1; V <= 4 && LEN > DATA[V] - 2; V++)
		;
	if (V > 4) {
		print "QR: text too long" > "/dev/stderr"
		exit 1
	}
	N = 17 + 4 * V
	ND = DATA[V]
	NE = ECN[V]
	if (MASK == "")
		MASK = 0

	# Bit stream: mode 0100, count, bytes, terminator, pad bytes 0xEC 0x11
	NB = 0
	for (i = 3; i >= 0; i--)
		B[NB++] = bit(4, i)
	for (i = 7; i >= 0; i--)
		B[NB++] = bit(LEN, i)
	for (k = 1; k <= LEN; k++)
		for (i = 7; i >= 0; i--)
			B[NB++] = bit(ORD[substr(TEXT, k, 1)], i)
	for (i = 0; i < 4 && NB < ND * 8; i++)
		B[NB++] = 0
	while (NB % 8)
		B[NB++] = 0
	for (k = 0; k < NB / 8; k++) {
		C[k] = 0
		for (i = 0; i < 8; i++)
			C[k] = C[k] * 2 + B[k * 8 + i]
	}
	for (k = NB / 8; k < ND; k++)
		C[k] = (k - NB / 8) % 2 ? 17 : 236

	# Reed-Solomon: GF(256) with 0x11d, generator of degree NE
	EXP[0] = 1
	for (i = 1; i < 255; i++) {
		EXP[i] = EXP[i - 1] * 2
		if (EXP[i] >= 256)
			EXP[i] = gfXor(EXP[i], 285)
	}
	for (i = 0; i < 255; i++)
		LOG[EXP[i]] = i
	G[0] = 1
	for (d = 0; d < NE; d++) {
		G[d + 1] = 0
		for (j = d + 1; j >= 1; j--)
			G[j] = gfXor(G[j], gfMul(G[j - 1], EXP[d]))
	}
	for (k = 0; k < ND + NE; k++)
		R[k] = k < ND ? C[k] : 0
	for (k = 0; k < ND; k++)
		if ((f = R[k]) != 0)
			for (j = 0; j <= NE; j++)
				R[k + j] = gfXor(R[k + j], gfMul(G[j], f))
	for (k = ND; k < ND + NE; k++)
		C[k] = R[k]

	# Function patterns
	finder(0, 0)
	finder(0, N - 7)
	finder(N - 7, 0)
	for (i = 8; i < N - 8; i++) {
		put(6, i, i % 2 == 0)
		put(i, 6, i % 2 == 0)
	}
	if (V > 1)
		for (r = -2; r <= 2; r++)
			for (c = -2; c <= 2; c++)
				put(N - 7 + r, N - 7 + c, (r == 2 || r == -2 || c == 2 || c == -2 || (r == 0 && c == 0)))
	# Format: ECC L (01) and mask, BCH(15, 5), XOR 0x5412
	FD = 8 + MASK
	REM = FD
	for (i = 0; i < 10; i++) {
		REM *= 2
		if (REM >= 1024)
			REM = gfXor(REM, 1335)
	}
	FMT = gfXor(FD * 1024 + REM, 21522)
	for (i = 0; i <= 5; i++)
		put(i, 8, bit(FMT, i))
	put(7, 8, bit(FMT, 6))
	put(8, 8, bit(FMT, 7))
	put(8, 7, bit(FMT, 8))
	for (i = 9; i < 15; i++)
		put(8, 14 - i, bit(FMT, i))
	for (i = 0; i < 8; i++)
		put(8, N - 1 - i, bit(FMT, i))
	for (i = 8; i < 15; i++)
		put(N - 15 + i, 8, bit(FMT, i))
	put(N - 8, 8, 1)

	# Codewords in zigzag from the bottom right, then mask
	i = 0
	for (right = N - 1; right >= 1; right -= 2) {
		if (right == 6)
			right = 5
		for (v = 0; v < N; v++)
			for (j = 0; j < 2; j++) {
				c = right - j
				r = (int((right + 1) / 2) % 2 == 0) ? N - 1 - v : v
				if (F[r, c])
					continue
				M[r, c] = i < (ND + NE) * 8 ? bit(C[int(i / 8)], 7 - i % 8) : 0
				i++
			}
	}
	for (r = 0; r < N; r++)
		for (c = 0; c < N; c++)
			if (!F[r, c]) {
				if (MASK == 0) m = (r + c) % 2 == 0
				else if (MASK == 1) m = r % 2 == 0
				else if (MASK == 2) m = c % 3 == 0
				else if (MASK == 3) m = (r + c) % 3 == 0
				else if (MASK == 4) m = (int(r / 2) + int(c / 3)) % 2 == 0
				else if (MASK == 5) m = (r * c) % 2 + (r * c) % 3 == 0
				else if (MASK == 6) m = ((r * c) % 2 + (r * c) % 3) % 2 == 0
				else m = ((r + c) % 2 + (r * c) % 3) % 2 == 0
				if (m)
					M[r, c] = 1 - M[r, c]
			}

	if (OUT == "matrix") {
		for (r = 0; r < N; r++) {
			s = ""
			for (c = 0; c < N; c++)
				s = s M[r, c]
			print s
		}
		exit
	}
	# Quiet zone of 4 modules
	for (r = -4; r < N + 4; r++) {
		s = ""
		for (c = -4; c < N + 4; c++)
			s = s ((r >= 0 && r < N && c >= 0 && c < N && M[r, c]) ? "\033[40m  " : "\033[47m  ")
		print s "\033[0m"
	}
}
'
}

banner() {
	cat << 'EOF'
              _          ___            _                 _ 
 _ __ ___    / \   __  _|_ _|       ___| | ___  _   _  __| |
| '_ ` _ \  / _ \  \ \/ /| |       / __| |/ _ \| | | |/ _` |
| | | | | |/ ___ \  >  < | |   _  | (__| | (_) | |_| | (_| |
|_| |_| |_/_/   \_\/_/\_\___| (_)  \___|_|\___/ \__,_|\__,_|

EOF
}

vmRunning() {
	[ -f "$DIR/vfkit.pid" ] && PID=$(cat "$DIR/vfkit.pid") && ps -p "$PID" -o comm= 2>/dev/null | grep -q vfkit
}

fileSize() {
	ls -ln "$1" 2>/dev/null | awk '{print $5}'
}

# Download with progress bar and resume (.part), retried: $1 url, $2 file, $3 expected size (empty: unknown)
download() {
	# Done, unless the size changed (new release, or a broken file): download it again
	[ -f "$2" ] && { [ -z "$3" ] || [ "$(fileSize "$2")" = "$3" ]; } && return
	rm -f "$2"
	# A .part larger than the file comes from another release
	[ -n "$3" ] && [ "$(fileSize "$2.part")" -gt "$3" ] 2>/dev/null && rm -f "$2.part"
	TRY=0
	until [ -n "$3" ] && [ "$(fileSize "$2.part")" = "$3" ]; do
		if curl -fL -C - --progress-bar -o "$2.part" "$1"; then
			[ -z "$3" ] && break
			[ "$(fileSize "$2.part")" = "$3" ] && break
		fi
		TRY=$((TRY + 1))
		[ $TRY -ge 30 ] && fail "download of $1 failed, run the script again to resume"
		echo "Download interrupted, resuming in 10 s"
		sleep 10
	done
	mv "$2.part" "$2"
}

# Port forwarding from the LAN (the phone of the QR code) to the VM: vmnet NAT is only reachable from this Mac
pfDown() {
	pfctl -q -a com.apple/maxi -F all 2>/dev/null
	[ -f "$DIR/pf.token" ] && pfctl -q -X "$(cat "$DIR/pf.token")" 2>/dev/null
	rm -f "$DIR/pf.token"
}

pfUp() {
	pfDown
	sysctl -w net.inet.ip.forwarding=1 > /dev/null
	# The anchors com.apple/* of /etc/pf.conf, loaded at boot by macOS: load it if missing
	pfctl -sA 2>/dev/null | grep -q com.apple || pfctl -q -f /etc/pf.conf > /dev/null 2>&1
	printf "rdr pass on %s inet proto tcp from any to (%s) port %s -> %s port %s\n" "$LAN_IF" "$LAN_IF" 80 "$VM_IP" 80 "$LAN_IF" "$LAN_IF" 443 "$VM_IP" 443 "$LAN_IF" "$LAN_IF" 9400:9608 "$VM_IP" "9400:*" | pfctl -q -a com.apple/maxi -f - || echo "Warning: no port forwarding from the LAN"
	pfctl -E 2>&1 | awk '/Token/ {print $NF}' > "$DIR/pf.token"
}

if [ -n "$POWEROFF" ]; then
	[ "$(id -u)" = 0 ] || exec sudo /bin/sh "$0" -p -d "$DIR"
	if vmRunning; then
		echo "Powering off the VM (vsock port 1)"
		nc -U "$DIR/vsock_1" < /dev/null > /dev/null 2>&1
		I=0
		while vmRunning && [ $I -lt 90 ]; do
			sleep 1
			I=$((I + 1))
		done
		vmRunning && { echo "No clean poweroff after 90 s: kill"; kill "$PID"; }
	else
		echo "The VM is not running"
	fi
	rm -f "$DIR/vfkit.pid"
	pfDown
	exit
fi

# Checks and confirmation as the user, then again as root with -y
if [ -z "$YES" ]; then
	banner
	[ "$(uname -s)" = "Darwin" ] || fail "this script is for macOS"
	if [ -z "$TEST" ]; then
		[ "$(uname -m)" = "arm64" ] || fail "an Apple silicon Mac (M1 or later) is needed"
		[ "$(sysctl -n sysctl.proc_translated 2>/dev/null)" = "1" ] && fail "the terminal runs under Rosetta, run it natively"
		[ "$(sysctl -n kern.hv_support 2>/dev/null)" = "1" ] || fail "virtualization is not available on this Mac"
		MAJOR=$(sw_vers -productVersion | cut -d. -f1)
		[ "$MAJOR" -ge 13 ] || fail "macOS 13 or later is needed"
	fi
	echo "This installs maxi.cloud in $DIR and starts it in a virtual machine:"
	echo "- downloads $ZIP_URL (small 46MB) and $IMG_URL (big 32 GB, resumable)"
	echo "- needs about 40 GB of free disk space"
	echo "- needs root privileges (sudo): network forwarding, virtual machine"
	printf "Proceed? [y/N] "
	read -r ANSWER < /dev/tty
	case "$ANSWER" in y|Y|yes|YES) ;; *) echo "Nothing done"; exit 0;; esac
fi
[ "$(id -u)" = 0 ] || exec sudo /bin/sh "$0" -y ${TEST:+-t} -d "$DIR"

mkdir -p "$DIR" || fail "cannot create $DIR"
cd "$DIR" || exit 1

# Download and extract
IMG_SIZE=$(curl -sfIL "$IMG_URL" | tr -d '\r' | awk 'tolower($1) == "content-length:" {n = $2} END {print n}')
[ -n "$IMG_SIZE" ] || fail "cannot reach $IMG_URL"
# Virtualization.framework only takes raw disks of whole 512-byte sectors (squashfs pads to 4 KiB)
[ "$IMG_SIZE" -ge 1048576 ] && [ $((IMG_SIZE % 512)) = 0 ] || fail "$IMG_URL is not a disk image ($IMG_SIZE bytes)"
NEED=$((IMG_SIZE + 5 * 1024 * 1024 * 1024))
[ "$(fileSize _osfull_.img)" = "$IMG_SIZE" ] && NEED=0
[ -f _osfull_.img.part ] && NEED=$((NEED - $(fileSize _osfull_.img.part)))
FREE=$(($(df -k "$DIR" | awk 'NR == 2 {print $4}') * 1024))
[ "$FREE" -ge "$NEED" ] || fail "not enough free space in $DIR: $((NEED / 1073741824)) GB needed, $((FREE / 1073741824)) GB free"

echo "Downloading maxi-macos.zip"
download "$ZIP_URL" maxi-macos.zip ""
if [ ! -f vfkit ] || [ ! -f Image ] || [ ! -f initramfs.cpio.gz ] || [ ! -f storage.ext4 ]; then
	rm -rf zip
	# ditto: storage.ext4 is 4 GiB, past the 32-bit sizes of old unzip
	ditto -x -k maxi-macos.zip zip || fail "cannot extract maxi-macos.zip"
	mv -f zip/vfkit zip/Image zip/initramfs.cpio.gz .
	# The data of the user: only the first time
	[ -f storage.ext4 ] || mv zip/storage.ext4 .
	rm -rf zip
fi
echo "Downloading _osfull_.img ($((IMG_SIZE / 1073741824)) GB)"
download "$IMG_URL" _osfull_.img "$IMG_SIZE"

# vfkit-unsigned: ad hoc signature with the entitlement of Virtualization.framework
cat > vfkit.entitlements << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>com.apple.security.virtualization</key>
	<true/>
</dict>
</plist>
EOF
chmod 755 vfkit
xattr -c vfkit 2>/dev/null
codesign --force --sign - --entitlements vfkit.entitlements vfkit 2>/dev/null || fail "cannot sign vfkit"

# Network: vmnet NAT (shared), gateway = this Mac on the bridge (192.168.64.1 unless changed in the vmnet plist).
# Fixed IP at the end of the /24, given by the kernel cmdline (the initramfs makes it a /32 via the gateway)
GW=$(defaults read /Library/Preferences/SystemConfiguration/com.apple.vmnet Shared_Net_Address 2>/dev/null)
[ -n "$GW" ] || GW=192.168.64.1
VM_IP=${GW%.*}.254
LAN_IF=$(route -n get default 2>/dev/null | awk '/interface:/ {print $2}')
LAN_IP=""
[ -n "$LAN_IF" ] && LAN_IP=$(ipconfig getifaddr "$LAN_IF")
[ -n "$LAN_IF" ] && pfUp

# Half of the RAM (2 to 8 GiB), half of the CPUs (1 to 4): no snapshot here, so more than 1 vCPU is fine
MEM=$(($(sysctl -n hw.memsize) / 2097152))
[ $MEM -gt 8192 ] && MEM=8192
[ $MEM -lt 2048 ] && MEM=2048
CPUS=$(($(sysctl -n hw.ncpu) / 2))
[ $CPUS -gt 4 ] && CPUS=4
[ $CPUS -lt 1 ] && CPUS=1

if vmRunning; then
	echo "The VM is already running (pid $PID)"
else
	# Same cmdline as container.sh for _os_, but hvc0 (virtio console) and PCI (virtio-pci)
	# Disks in the order of the initramfs: vda storage (upper), vdb _osfull_.img (lower)
	CMDLINE="console=hvc0 reboot=k panic=1 ip=$VM_IP::$GW:255.255.255.255::eth0:off:$GW -- systemd"
	rm -f vsock_1
	: > console.log
	nohup "$DIR/vfkit" --cpus "$CPUS" --memory "$MEM" --bootloader "linux,kernel=$DIR/Image,initrd=$DIR/initramfs.cpio.gz,cmdline=\"$CMDLINE\"" --device "virtio-blk,path=$DIR/storage.ext4" --device "virtio-blk,path=$DIR/_osfull_.img" --device "virtio-net,nat,mac=$VM_MAC" --device "virtio-serial,logFilePath=$DIR/console.log" --device virtio-rng --device "virtio-vsock,port=1,socketURL=$DIR/vsock_1,connect" > vfkit.log 2>&1 &
	echo $! > vfkit.pid
	echo "VM started: $CPUS vCPU, $MEM MiB, IP $VM_IP (console: $DIR/console.log)"
fi

printf "Waiting for the web server of the VM"
I=0
until curl -sk -o /dev/null --max-time 3 "https://$VM_IP/"; do
	vmRunning || { echo; tail -20 vfkit.log; tail -20 console.log; fail "the VM stopped"; }
	I=$((I + 1))
	[ $I -ge 100 ] && { echo; tail -20 console.log; fail "no answer from https://$VM_IP after 5 min"; }
	printf "."
	sleep 3
done
echo

URL=https://$VM_IP
[ -n "$LAN_IP" ] && URL=https://$LAN_IP
banner
echo "Scan this QR Code to go to the maxi.cloud app:"
qrShow "$URL"
echo "From this Mac: https://$VM_IP"
[ -n "$LAN_IP" ] && echo "From your phone or the LAN: https://$LAN_IP"
echo "Power off: sudo sh $0 -p"
