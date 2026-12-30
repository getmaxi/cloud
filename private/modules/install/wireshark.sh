#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

debconf-set-selections < $PP/preseed/wireshark.cfg
apt-get -y install tshark
