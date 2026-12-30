#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

debconf-set-selections < $PP/preseed/postfix.cfg
# procmail: mailbox_command of main.cf
apt-get -y install postfix swaks s-nail procmail
