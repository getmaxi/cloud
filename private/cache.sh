#!/bin/sh

helper() {
echo "*******************************************************"
echo "Usage for cache [-f build/cache.tbz2 -h -n]"
echo "Makes cache.tbz2: the source of every download or clone module and some extra repositories"
echo "by the install scripts at its revision, without .git. Extracted in /home/ai/build/cache during install"
echo "h:	Print this usage and exit"
echo "n:	cache.tbz2 is already extracted"
exit 0
}

FILE=/tmp/1/cache.tbz2
DISK=/tmp/2
EXTRACTED=0
while getopts f:hn opt; do
	case "$opt" in
		f) FILE=$OPTARG;;
		h) helper;;
		n) EXTRACTED=1;;
	esac
done

if [ "m`id -u`" != "m0" ]; then
	echo "You need to be root"
	exit 0
fi

if [ $EXTRACTED = 0 -a ! -f $FILE ]; then
	echo "File $FILE doesn't exist"
	exit
fi

HOMEAI=$DISK/home/ai
if [ ! -d $HOMEAI ]; then
	echo "Folder $HOMEAI doesn't exist"
	exit
fi

DATESTARTM=`date +%s`

cd `dirname $0`
echo "Current directory is now `pwd`"
PP=`pwd`

. $PP/modules-install-helper.sh > /dev/null
CACHEDIR=$PP/../build/cache
export CLONEDIR=$PP/../build/cache/clone

# Start from the previous archive: CLONE only fetches the trees that are missing or at another revision
if [ $EXTRACTED = 0 -a -f $FILE ]; then
	#rm -rf $CACHEDIR
	mkdir -p $CACHEDIR
	echo "Extraction of cache.tbz2"
	tar -I lbzip2 -xpf $FILE -C $PP/../build
elif [ ! -d $CACHEDIR ]; then
	echo "Directory $CACHEDIR doesn't exist"
	exit
fi

ERROR=0
KEEP=""
for F in $PP/modules/*.json; do
	[ "$(jq -r .installMethod "$F")" = "clone" ] || continue
	NAME=$(basename "$F" .json)
	echo "Clone $NAME"
	CLONE "$(jq -r .github "$F")" "$(jq -r .version "$F")" "$NAME" || { echo "ERROR: $NAME"; ERROR=1; }
	KEEP="$KEEP $NAME"
done
# CLONE lines of the install scripts with literal arguments (CLONE owner/repo revision [name])
for L in $(sed -n '/\$/!s/^CLONE \([^|]*[^| ]\).*$/\1/p' $PP/modules/install/*.sh | tr ' ' ':'); do
	set -- $(echo "$L" | tr ':' ' ')
	NAME=${3:-$(basename "$1")}
	echo "Clone $NAME"
	CLONE "$1" "$2" "$NAME" || { echo "ERROR: $NAME"; ERROR=1; }
	KEEP="$KEEP $NAME"
done
# Trees of modules that are no longer cloned
for D in $(ls $CLONEDIR); do
	case " $KEEP " in
		*" $D "*) ;;
		*) echo "Remove $D"; rm -rf "$CLONEDIR/$D";;
	esac
done

if [ "$ERROR" = "1" ]; then
	echo "Some clones failed: build/clone.tbz2 not updated"
	exit 1
fi

rm -f /tmp/a.sh
echo "################################"
echo "Cache pip: `du -sh $PP/../build/cache/pip`"
echo "Disk pip: `du -sh $HOMEAI/.cache/pip`"
echo " rm -rf $PP/../build/cache/pip" | tee -a /tmp/a.sh
echo " cp -a $HOMEAI/.cache/pip $PP/../build/cache" | tee -a /tmp/a.sh
echo "################################"
echo "Cache npm: `du -sh $PP/../build/cache/npm`"
echo "Disk npm: `du -sh $HOMEAI/.npm`"
echo " rm -rf $PP/../build/cache/npm" | tee -a /tmp/a.sh
echo " cp -a $HOMEAI/.npm $PP/../build/cache/npm" | tee -a /tmp/a.sh
echo "################################"
echo "Cache go: `du -sh $PP/../build/cache/go`"
echo "Disk go: `du -sh $HOMEAI/go`"
echo " rm -rf $PP/../build/cache/go" | tee -a /tmp/a.sh
echo " cp -a $HOMEAI/go $PP/../build/cache" | tee -a /tmp/a.sh
echo "################################"
echo "Cache pnpm: `du -sh $PP/../build/cache/pnpmstore`"
echo "Disk pnpm: `du -sh $HOMEAI/.local/share/pnpm`"
echo " rm -rf $PP/../build/cache/pnpmstore" | tee -a /tmp/a.sh
echo " cp -a $HOMEAI/.local/share/pnpm $PP/../build/cache/pnpmstore" | tee -a /tmp/a.sh
echo "################################"
echo "Cache yarn berry: `du -sh $PP/../build/cache/yarnberry`"
echo "Disk yarn berry: `du -sh $HOMEAI/.yarn/berry`"
echo " rm -rf $PP/../build/cache/yarnberry" | tee -a /tmp/a.sh
echo " cp -a $HOMEAI/.yarn/berry $PP/../build/cache/yarnberry" | tee -a /tmp/a.sh
echo "################################"
echo "Cache yarn: `du -sh $PP/../build/cache/yarn`"
echo "Disk yarn: `du -sh $DISK/usr/local/share/.cache/yarn`"
echo " rm -rf $PP/../build/cache/yarn" | tee -a /tmp/a.sh
echo " cp -a $DISK/usr/local/share/.cache/yarn $PP/../build/cache" | tee -a /tmp/a.sh
echo "################################"
echo "Cache composer: `du -sh $PP/../build/cache/composer`"
echo "Disk composer: `du -sh $HOMEAI/.cache/composer`"
echo " rm -rf $PP/../build/cache/composer" | tee -a /tmp/a.sh
echo " cp -a $HOMEAI/.cache/composer $PP/../build/cache" | tee -a /tmp/a.sh
echo "################################"
echo "Need copy download:"
while read F; do
	echo " cp $HOMEAI/build/cache/download/$F $PP/../build/cache/download/" | tee -a /tmp/a.sh
done < $HOMEAI/build/cache/download/.wget-downloaded
echo "################################"
ls $PP/../build/cache/download > /tmp/a
echo "Not needed anymore download:"
for F in `grep -Fxvf $HOMEAI/build/cache/download/.wget-used /tmp/a | xargs`; do
	echo " rm -f $PP/../build/cache/download/$F" | tee -a /tmp/a.sh
done
rm -f /tmp/a
echo "################################"
echo "Need copy apt:"
ls $PP/../build/cache/apt-archives/ > /tmp/a
ls $DISK/var/cache/apt/archives/ > /tmp/b
for F in `grep -Fxvf /tmp/a /tmp/b | xargs`; do
	if [ "$F" != "partial" ]; then
		echo " cp $DISK/var/cache/apt/archives/$F $PP/../build/cache/apt-archives/" | tee -a /tmp/a.sh
	fi
done
rm -f /tmp/a /tmp/b
echo "\nDeal manually with caches. Continue? Type No to exit"
read answer
if [ "$answer" = "No" -o "$answer" = "no" ]; then
	exit
fi
rm -f $FILE
echo "Creation of cache.tbz2"
tar -I lbzip2 -cpf $FILE -C $PP/../build cache
sync
ls -l $FILE
echo "\n$FILE created. To clean up:"
echo " rm -rf $CACHEDIR"

DATEFINISHM=`date +%s`
DELTAM=$((DATEFINISHM - DATESTARTM))
echo "Duration script: $((DELTAM / 60))m $((DELTAM % 60))s"
