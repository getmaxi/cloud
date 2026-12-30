#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

debconf-set-selections < $PP/preseed/redmine.cfg
apt-get -y install redmine puma
