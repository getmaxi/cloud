#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# WordPress of wordpress.org (Debian's package is 6.8: current plugins need newer ones) in $DIR, read-only. wp-config.php and
# wp-content (themes, plugins, uploads) are in /disk/admin/modules/wordpress
apt-get -y install php-mysql php-gd
cd /home/ai/build
WGET https://wordpress.org/wordpress-${VERSION}.tar.gz
rm -rf $DIR
mkdir -p $DIR
tar -xzf wordpress-${VERSION}.tar.gz -C $DIR --strip-components=1 || exit 1
[ -f $DIR/wp-includes/version.php ] || exit 1
cd $DIR
# The default content (themes, Akismet) seeds wp-content of the reset. Hello Dolly not installed
mv wp-content wp-content.bak
rm -f wp-content.bak/plugins/hello.php
ln -sf /disk/admin/modules/wordpress/wp-content wp-content
ln -sf /disk/admin/modules/wordpress/wp-config.php wp-config.php
rm -f wp-config-sample.php readme.html
