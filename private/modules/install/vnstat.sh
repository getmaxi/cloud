#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The package enables vnstat.service (vnstatd), which collects the counters in /var/lib/vnstat
apt-get -y install vnstat
