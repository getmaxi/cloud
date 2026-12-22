#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# A WordPress store of its own: WordPress of wordpress.org (WooCommerce needs a newer one than the wordpress module of Debian)
# in $DIR, WooCommerce in $DIR/plugin (copied into wp-content by the reset: the plugin stays updatable from the admin pages).
# wp-config.php and wp-content are in /disk/admin/modules/woocommerce
WPVERSION=7.2
cd /home/ai/build
WGET https://wordpress.org/wordpress-${WPVERSION}.tar.gz
WGET https://downloads.wordpress.org/plugin/woocommerce.${VERSION}.zip
rm -rf $DIR
mkdir -p $DIR
tar -xzf wordpress-${WPVERSION}.tar.gz -C $DIR --strip-components=1 || exit 1
mkdir -p $DIR/plugin
unzip -q -d $DIR/plugin woocommerce.${VERSION}.zip || exit 1
[ -f $DIR/plugin/woocommerce/woocommerce.php ] || exit 1
cd $DIR
# The default content (themes, plugins) seeds wp-content of the reset. Akismet and Hello Dolly not installed in the store
mv wp-content wp-content.bak
rm -rf wp-content.bak/plugins/akismet wp-content.bak/plugins/hello.php
ln -sf /disk/admin/modules/woocommerce/wp-content wp-content
ln -sf /disk/admin/modules/woocommerce/wp-config.php wp-config.php
rm -f wp-config-sample.php readme.html license.txt
