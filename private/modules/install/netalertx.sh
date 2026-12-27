#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The scanners need raw sockets on the LAN
apt-get -y install arp-scan nmap traceroute nbtscan net-tools snmp avahi-utils sqlite3 php-sqlite3
FILE=netalertx-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/netalertx/NetAlertX/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $DIR
mkdir $DIR
tar -xzf $FILE -C $DIR --strip-components=1 || exit 1
cd $DIR
"$PIPSH" -f $DIR/venv -s
PIP_CONFIG_FILE=/dev/null $DIR/venv/bin/pip install -r requirements.txt || exit 1
# Its folders are given by the NETALERTX_* variables of the service and of Apache
sed -i 's/host="0.0.0.0", port=graphql_port/host="127.0.0.1", port=graphql_port/' server/api_server/api_server_start.py
date +%s > front/buildtimestamp.txt
echo "$VERSION" > .VERSION
[ -d $DIR/front ] || exit 1
