#!/bin/sh

helper() {
echo "*******************************************************"
echo "Usage for init [-h]"
echo "h:		Print this usage and exit"
exit 0
}

if [ "m`id -u`" != "m0" ]; then
	echo "You need to be root"
	exit 0
fi

while getopts h opt
do
	case "$opt" in
		h) helper;;
	esac
done

`dirname $0`/container.sh -i

echo "Init done"
