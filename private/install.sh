#!/bin/sh

#On PC
cat > /dev/null << EOF
tar --exclude="private/modules/icons" --exclude="private/modules/images" -cjpf a.tbz2 app/ auth/ kernel/ rootfs/ screenAvr/ moduleApache2/ pam/ moduleIpApache2/ private/install.sh private/modules-install-helper.sh private/modules-clean.sh private/proprietary-ai.sh private/modules/ private/preseed/ private/patch/ build/screen
cp a.tbz2 /tmp/2/home/ai
rm a.tbz2
cp build/img/cache.tbz2 /tmp/2/home/ai
mkdir /tmp/2/home/ai/build; cp -a build/cache/ /tmp/2/home/ai/build/
EOF

#On device
cat > /dev/null << EOF
sudo -s
sed -i -e 's|/root|/home/ai|' /etc/passwd
echo "ai ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers.d/90-ai-user
exit

sudo -s
iw dev wlan0 set power_save off
tar -xjpf a.tbz2
rm a.tbz2
build/screen -RD

private/install.sh 2>&1 | tr -d "\000" | tee log
EOF

helper() {
echo "*******************************************************"
echo "Usage for install [-c -h]"
echo "c:	Clean all build files"
echo "h:	Print this usage and exit"
exit 0
}

CLEANBUILD=0
#First install based on presence or not of /disk
FIRSTINSTALL=`([ -d /disk ] && echo 0) || echo 1`
while getopts ch opt; do
	case "$opt" in
		c) CLEANBUILD=1;;
		h) helper;;
	esac
done

if [ "m`id -u`" != "m0" ]; then
	echo "You need to be root"
	exit 0
fi

cd `dirname $0`
echo "Current directory is now `pwd`"
PP=`pwd`

echo "################################"
echo "Install: Start"
echo "Install: `date`"
echo "################################"
DATESTART=`date +%s`

# The daily apt jobs of the system hold the apt lock: off until the next boot, and apt waits for the lock instead of failing
systemctl mask --runtime --now apt-daily.timer apt-daily-upgrade.timer
echo 'DPkg::Lock::Timeout "600";' > /run/apt-build.conf
export APT_CONFIG=/run/apt-build.conf

#Begin first install specific
if [ $FIRSTINSTALL = 1 ]; then

echo "################################"
echo "Initial"
echo "################################"
cd /home/ai
mkdir -p /home/ai/build
sed -i -e 's|# "\\e\[5~": history-search-backward|"\\e\[5~": history-search-backward|' /etc/inputrc
sed -i -e 's|# "\\e\[6~": history-search-forward|"\\e\[6~": history-search-forward|' /etc/inputrc
sed -i -e 's|%sudo	ALL=(ALL:ALL) ALL|%sudo	ALL=(ALL:ALL) NOPASSWD:ALL|' /etc/sudoers
sed -i -e 's|HISTSIZE=.*|HISTSIZE=-1|' /home/ai/.bashrc
sed -i -e 's|HISTFILESIZE=.*|HISTFILESIZE=-1|' /home/ai/.bashrc
ln -sf /lib/systemd/system/serial-getty@.service /etc/systemd/system/getty.target.wants/serial-getty@ttyGS0.service
cat > /etc/fstab <<EOF
proc            /proc           proc    defaults          0       0
LABEL=rootfs  /               ext4    defaults,noatime  0       1
#LABEL=rootfs  /disk           ext4    defaults,noatime  0       1
EOF
fatlabel /dev/nvme0n1p1 bootfs
e2label /dev/nvme0n1p2 rootfs
mkdir /disk
adduser --comment Administrator --home /disk/admin --disabled-password admin
usermod -a -G adm,dialout,cdrom,audio,video,plugdev,games,users,input,render,netdev,spi,i2c,gpio,bluetooth admin
sed -i -e 's|# User privilege specification|# User privilege specification\nadmin ALL=(ALL:ALL) NOPASSWD: /sbin/shutdown -h now, /sbin/reboot, /usr/local/modules/_core_/reset.sh, /usr/local/modules/_core_/container.sh, /usr/local/modules/_core_/hibernation.sh, /usr/local/modules/_core_/img.sh|' /etc/sudoers
# better-auth runs hibernation.sh -s for every idle module: no syslog line nor PAM session (pam_unix, pam.sh) for it
echo 'Defaults!/usr/local/modules/_core_/hibernation.sh !log_allowed, !pam_session' > /etc/sudoers.d/maxi-hibernation
chmod 440 /etc/sudoers.d/maxi-hibernation
usermod -a -G adm,dialout,cdrom,audio,video,plugdev,games,users,input,render,netdev,spi,i2c,gpio,bluetooth ai
usermod -a -G sudo ai
mkdir -p /usr/local/modules/_core_
mkdir -p /home/ai/build/_modulesInstalled
mkdir -p /disk/admin/modules/_config_

echo "################################"
echo "Fix locale"
echo "################################"
sed -i -e 's/# en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' /etc/locale.gen
locale-gen

echo "################################"
echo "Update"
echo "################################"
apt-get update

apt-get -y install lbzip2
if [ -f /home/ai/cache.tbz2 ]; then
	echo "################################"
	echo "Extraction cache.tbz2"
	echo "################################"
	tar -I lbzip2 -xpf /home/ai/cache.tbz2 -C /home/ai/build
fi
if [ -d /home/ai/build/cache ]; then
	echo "################################"
	echo "Moving cache folders"
	echo "################################"
	mv /home/ai/build/cache/apt-archives/* /var/cache/apt/archives/
	rm -rf /home/ai/.cache/pip
	mkdir -p /home/ai/.cache
	mv /home/ai/build/cache/pip /home/ai/.cache
	rm -rf /home/ai/.npm
	mv /home/ai/build/cache/npm /home/ai/.npm
	rm -rf /home/ai/go
	mv /home/ai/build/cache/go /home/ai
	rm -rf /home/ai/.local/share/pnpm
	mkdir -p /home/ai/.local/share
	mv /home/ai/build/cache/pnpmstore /home/ai/.local/share/pnpm
	rm -rf /home/ai/.yarn/berry
	mkdir -p /home/ai/.yarn
	mv /home/ai/build/cache/yarnberry /home/ai/.yarn/berry
	rm -rf /usr/local/share/.cache/yarn
	mkdir -p /usr/local/share/.cache
	mv /home/ai/build/cache/yarn /usr/local/share/.cache
	rm -rf /home/ai/.cache/composer
	mv /home/ai/build/cache/composer /home/ai/.cache
	chown -R root:root /home/ai/.cache /home/ai/.npm /home/ai/go /home/ai/.local/share/pnpm /home/ai/.yarn /usr/local/share/.cache/yarn 2> /dev/null
fi
if [ -f /home/ai/cache.tbz2 ]; then
	rm -f /home/ai/cache.tbz2
fi

echo "################################"
echo "Upgrade"
echo "################################"
sed -i -e "s/Suites: trixie trixie-updates/Suites: trixie trixie-updates trixie-backports/" /etc/apt/sources.list.d/debian.sources
apt-get -y upgrade

echo "################################"
echo "Basic apt"
echo "################################"
apt-get -y install jq rsync
apt-get -y install evtest qrencode dos2unix lrzsz libpam-oath oathtool cryptsetup-bin lsof hdparm screen figlet toilet composer network-manager bind9 acl telnet netcat-openbsd socat pamtester expect rsyslog ninja-build node-typescript
apt-get -y install liboath-dev libinput-dev libboost-dev libboost-system-dev libboost-thread-dev libboost-filesystem-dev libcurl4-openssl-dev libssl-dev libbluetooth-dev libturbojpeg0-dev libldap-dev libsasl2-dev apache2-dev libpam0g-dev libnm-dev libjwt-dev libsystemd-dev libdb-dev libprotobuf32 libjpeg62-turbo-dev

#End first install specific
fi

echo "################################"
echo "Build swap"
echo "################################"
# The builds of dify/langfuse (Turbopack, rust, 4 node workers) go past the RAM of the Pi5: without swap the kernel thrashes,
# the board hangs and the watchdog reboots it. The zram is off during the build: its compressed pages are RAM outside the
# memory cgroup of the install scripts. The swap file is removed in Cleanup, zram comes back at the next boot
SWAPFILE=/swapfile-build
SWAPSIZE=16G
swapoff -a
rm -f $SWAPFILE
fallocate -l $SWAPSIZE $SWAPFILE && chmod 600 $SWAPFILE && mkswap $SWAPFILE > /dev/null && swapon $SWAPFILE
swapon --show
# Each install script runs in a scope with all the RAM but MEMRESERVE (services, sshd, screen): an install out of memory
# is killed alone by the kernel (exit 137, listed in _modulesFailed) instead of hanging the board
MEMRESERVE=1572864
RUN=
if [ -d /run/systemd/system ]; then
	MEMMAX=$(($(awk '/^MemTotal:/ {print $2}' /proc/meminfo) - MEMRESERVE))K
	RUN="systemd-run --scope --quiet --collect -p MemoryMax=$MEMMAX -p OOMPolicy=kill"
	echo "Install scripts limited to $MEMMAX of RAM"
fi

MM=$PP/modules
INSTALL_LIST=`find $MM -name "*.json" -printf "%f\n" | sort`
INSTALL_TOTAL=`echo "$INSTALL_LIST" | wc -l`
INSTALL_COUNT=1
# The tree of a clone module at the revision of its json (CLONE of modules-install-helper.sh), when cache.tbz2 doesn't have it
clone() {
	echo "Clone $1"
	(. "$PP/modules-install-helper.sh" > /dev/null; CLONE "$(jq -r .github "$PP/modules/$1.json")" "$(jq -r .version "$PP/modules/$1.json")" "$1")
}

# Removes the build tree and the clone of an installed module (cache.tbz2 keeps the clone, clone() fetches it again).
# Symlinks of the module into them are retargeted into the module; a tree still linked from the module is kept
cleanBuild() {
	D=/usr/local/modules/$1
	for T in /home/ai/build/$1 /home/ai/build/cache/clone/$1; do
		[ -d "$T" ] && [ ! -L "$T" ] || continue
		if [ -d "$D" ]; then
			find "$D" -type l -lname "$T/*" | while read -r L; do
				R=$D/$(readlink "$L" | cut -c $((${#T} + 2))-)
				[ -e "$R" ] && ln -sfn "$R" "$L"
			done
		fi
		L=$(find "$D" /usr/local/bin -type l -lname "$T/*" 2> /dev/null | head -n 1)
		if [ -n "$L" ]; then
			echo "WARNING: $T kept, linked from $L"
		else
			echo "Remove $T ($(du -sh "$T" | cut -f 1))"
			rm -rf "$T"
		fi
	done
}

beep() {
	if [ ! -f /tmp/nobuzzer ]; then
		if [ -d /sys/module/dongle ]; then
			if [ "$1" = "loud" ]; then
				echo 1 > /sys/devices/platform/dongle/buzzer
			else
				echo 10000 > /sys/devices/platform/dongle/buzzerClick
			fi
		else
			PWM=/sys/bus/platform/devices/1f00098000.pwm/pwm
			if [ ! -d $PWM ]; then
				dtoverlay pwm pin=12 func=4
				sleep 1
			fi
			PWM=$(echo $PWM/pwmchip*)
			[ -d "$PWM" ] || return
			if [ ! -d $PWM/pwm0 ]; then
				echo 0 > $PWM/export
			fi
			if [ "$1" = "loud" ]; then
				echo 322580 > $PWM/pwm0/period
				echo 161290 > $PWM/pwm0/duty_cycle
			else
				echo 75000 > $PWM/pwm0/period
				echo 37500 > $PWM/pwm0/duty_cycle
			fi
			echo 1 > $PWM/pwm0/enable
			sleep 0.1
			echo 0 > $PWM/pwm0/enable
		fi
	fi
}

installModule() {
	if [ -z $1 ]; then
		return
	fi
	LIST=`jq -r '.default.dependencies // [] | join(" ")' $PP/modules/$1.json 2> /dev/null`
	for MM in $LIST; do
		installModule $MM
	done
	if [ ! -f /home/ai/build/_modulesInstalled/$1 ]; then
		echo "################################"
		echo "Install: $1 ($INSTALL_COUNT / $INSTALL_TOTAL)"
		echo "################################"
		DATESTARTM=`date +%s`
		# Started but neither installed nor failed: the board died during it in a previous run, don't loop on it after a reboot
		if [ -f /home/ai/build/_modulesStarted/$1 ]; then
			echo "Install failed: $1 (the previous run died during it)"
			echo "$1" >> /home/ai/build/_modulesFailed
			touch /home/ai/build/_modulesInstalled/$1
			rm -f /home/ai/build/_modulesStarted/$1
			INSTALL_COUNT=$((INSTALL_COUNT + 1))
			return
		fi
		mkdir -p /home/ai/build/_modulesStarted
		touch /home/ai/build/_modulesStarted/$1
		sync
		if [ "$(jq -r .installMethod $PP/modules/$1.json)" = "clone" ]; then
			clone $1
		fi
		if [ -f $PP/modules/install/$1.sh ]; then
			PP=$PP $RUN $PP/modules/install/$1.sh
			STATUS=$?
			# The failures of the night, in the log and listed together (an install script ends with || exit 1 on its checks)
			if [ $STATUS = 137 ]; then
				echo "Install failed: $1 (killed, out of memory)"
				echo "$1" >> /home/ai/build/_modulesFailed
			elif [ $STATUS != 0 ]; then
				echo "Install failed: $1 (exit $STATUS)"
				echo "$1" >> /home/ai/build/_modulesFailed
			fi
			if [ -d /usr/local/modules/$1 ]; then
				$PP/modules-clean.sh /usr/local/modules/$1
			fi
			if [ $CLEANBUILD = 1 ]; then
				cleanBuild $1
			fi
		else
			echo "File $1.sh doesn't exist"
		fi
		touch /home/ai/build/_modulesInstalled/$1
		rm -f /home/ai/build/_modulesStarted/$1
		DATEFINISHM=`date +%s`
		DELTAM=$((DATEFINISHM - DATESTARTM))
		echo "Duration: $1 in $((DELTAM / 60))m $((DELTAM % 60))s ($INSTALL_COUNT / $INSTALL_TOTAL)"
		INSTALL_COUNT=$((INSTALL_COUNT + 1))
		beep
	fi
}

installModulesByType() {
	echo "################################"
	echo "Install:Type $1"
	echo "################################"
	for NAME in $INSTALL_LIST; do
		TYPE=`jq -r .installMethod $PP/modules/$NAME`
		if [ "$TYPE" = "$1" ]; then
			installModule ${NAME%.json}
		fi
	done
}

installModulesList() {
	for mm in $1; do
		installModule $mm
	done
}

echo "################################"
echo "Install: Modules Early"
echo "################################"
# pcpp: needed by the build of _core_
installModulesList "mysql postfix python node pcpp"

installModulesByType "apt"

installModulesByType "apt-source"

installModulesByType "deb"

installModulesByType "install"

installModulesByType "download"

echo "################################"
echo "Some npm Packages"
echo "################################"
npm -g install @vue/cli cordova-res serve

echo "################################"
echo "postfixparser"
echo "################################"
cd /home/ai/build
git clone https://github.com/Privex/python-loghelper
cd python-loghelper
python3 setup.py install
cd ..
git clone https://github.com/Privex/python-helpers
cd python-helpers
python3 setup.py install
cd ../..

installModulesByType "npm"

installModulesByType "pip"

installModulesByType "clone"

echo "################################"
echo "Install: Catch all"
echo "################################"
for NAME in $INSTALL_LIST; do
	TYPE=`jq -r .installMethod $PP/modules/$NAME`
	if [ "$TYPE" = "none" ]; then
		echo "################################"
		echo "Install: Not doing ${NAME%.json} ($INSTALL_COUNT / $INSTALL_TOTAL)"
		echo "################################"
		INSTALL_COUNT=$((INSTALL_COUNT + 1))
	else
		installModule ${NAME%.json}
	fi
done

echo "################################"
echo "Services"
echo "################################"
cd /home/ai
cp -a $PP/modules/services/* /etc/systemd/system/

#Begin first install specific
if [ $FIRSTINSTALL = 1 ]; then
$PP/proprietary-ai.sh

echo "################################"
echo "Rootfs"
echo "################################"
cd /home/ai
chown -R root:root rootfs
chown -R admin:admin rootfs/disk/admin
cp -a rootfs/* /
rm -rf rootfs
# admin isn't always 1001 (lpadmin of the base image can take 1001)
sed -i -e "s/^virtual_uid_maps = static:1001$/virtual_uid_maps = static:$(id -u admin)/" -e "s/^virtual_gid_maps = static:1001$/virtual_gid_maps = static:$(id -g admin)/" /etc/postfix/main.cf
sed -i -e "s/^default_uid 1001$/default_uid $(id -u admin)/" -e "s/^default_gid 1001$/default_gid $(id -g admin)/" /disk/admin/modules/mtp/umtprd.conf
chown -R root:root /usr/local
chown -R ai:ai /home/ai
chown -R admin:www-data /usr/local/modules/libreqr/css
chown -R www-data:admin /disk/admin/modules/roundcube
chown -R www-data:admin /usr/local/modules/limesurvey/tmp
chown -R admin:www-data /usr/local/modules/twofauth/
chown -R admin:admin /usr/local/modules/lobechat/.next/cache /usr/local/modules/lobechat/.next/server
chown -R admin:admin /usr/local/modules/openwebui/lib/python3.11/site-packages/open_webui/static/
# Home Assistant installs the library of an integration (Hue, Cast, HomeKit...) when it is added
chown -R admin:admin /usr/local/modules/homeassistant/bin /usr/local/modules/homeassistant/lib
mv /var/lib/mysql /disk/admin/modules
chown mysql:mysql /disk/admin/modules/mysql
ln -sf /disk/admin/modules/mysql /var/lib/mysql
chown -R admin:admin /disk/admin/modules/metube
adduser admin www-data
cat >> /disk/admin/.bashrc <<'EOF'
# webssh2 /access/?cmd: pre-type the command (hex in MAXI_CMD), never run it
if [ -n "$MAXI_CMD" ] && [[ $- == *i* ]]; then
	CMD=$(printf '%b' "$(printf '%s' "$MAXI_CMD" | tr -cd '0-9a-f' | sed 's/../\\x&/g')" | tr -d '\000-\037\177')
	unset MAXI_CMD
	CMD=${CMD//\\/\\\\}
	CMD=${CMD//\"/\\\"}
	bind "\"\e[0n\": \"$CMD\""
	printf '\e[5n'
	unset CMD
fi
EOF

echo "################################"
echo "Cleanup"
echo "################################"
apt-get -y purge python3-rpi-lgpio rpicam-apps-core rpicam-apps-lite
# Its work (user, hostname, ssh, keyboard) is done once at the first boot of Raspberry Pi OS. After that it only writes /etc/hosts again at each boot
apt-get -y purge cloud-init rpi-cloud-init-mods
rm -rf /etc/cloud /var/lib/cloud
apt-get -y autoremove
rm -rf /lib/modules/6.18.50*
rm -f /etc/udev/rules.d/99-rpi-keyboard.rules
rm -f /etc/systemd/system/multi-user.target.wants/nginx.service
rm -f /etc/systemd/system/multi-user.target.wants/named.service
rm -f /etc/systemd/system/multi-user.target.wants/sshswitch.service
rm -rf /root /lost+found /usr/local/games /opt/containerd /opt/pigpio
rm -rf /var/lib/bluetooth /var/lib/docker /var/lib/raspberrypi /var/lib/NetworkManager /var/cache-admin
mkdir /var/cache-admin /var/log/_core_ /var/log/zigbee2mqtt /var/log/triliumnotes
chown admin:admin /var/cache-admin /var/log/_core_ /var/log/zigbee2mqtt /var/log/triliumnotes /var/log/invidious
chmod 755 /var/log/apache2
# Journal kept across reboots (40-rpi-volatile-storage.conf of Raspberry Pi OS keeps it in RAM): the cause of a reboot
# and the setup logs aren't lost
mkdir -p /etc/systemd/journald.conf.d
printf '[Journal]\nStorage=persistent\nSystemMaxUse=200M\n' > /etc/systemd/journald.conf.d/50-maxi-persistent.conf
journalctl --rotate
journalctl --vacuum-time=1s

#End first install specific
fi

swapoff $SWAPFILE
rm -f $SWAPFILE

beep "loud"
beep "loud"
beep "loud"
echo "################################"
echo "Install: Finish"
echo "Install: `date`"
echo "################################"
sync
sync
date
DATEFINISH=`date +%s`
DELTA=$((DATEFINISH - DATESTART))
echo "Install: Duration $((DELTA / 3600))h $(((DELTA % 3600) / 60))m $((DELTA % 60))s"
