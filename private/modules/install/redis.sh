#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

apt-get -y install redis-server
# One database per module that needs one: 16 are not enough
sed -i -e "s/^databases .*/databases 64/" /etc/redis/redis.conf
DATATODISK redis redis-server.service
systemctl restart redis-server.service
redis-cli ping
