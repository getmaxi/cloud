#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

apt-get -y install sshpass
mkdir -p $DIR
cd $DIR
npm init -y
npm install wetty@${VERSION#v}
# suspendNever: started at boot (like postfix), no reset script. The unit is copied to /etc/systemd/system after the module installs
ln -sf /etc/systemd/system/wetty.service /etc/systemd/system/multi-user.target.wants/wetty.service
