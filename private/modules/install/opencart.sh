#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# upload/ of the release in $DIR/www (DocumentRoot) without its installer, kept in $DIR/install for the reset (out of the web root,
# its DIR_OPENCART patched). The configs, the images (uploads) and system/storage are in /disk/admin/modules/opencart
FILE=opencart-${VERSION}.zip
cd /home/ai/build
WGET https://github.com/opencart/opencart/releases/download/${VERSION}/$FILE
rm -rf $DIR /home/ai/build/$MODULE
mkdir -p /home/ai/build/$MODULE $DIR
unzip -q -d /home/ai/build/$MODULE $FILE || exit 1
mv /home/ai/build/$MODULE/upload $DIR/www
cp /home/ai/build/$MODULE/LICENSE.md $DIR/
rm -rf /home/ai/build/$MODULE
cd $DIR
mv www/install install
sed -i -e "s|^define('DIR_OPENCART', .*|define('DIR_OPENCART', '$DIR/www/');|" \
	-e "s|^define('DIR_APPLICATION', DIR_OPENCART . 'install/');|define('DIR_APPLICATION', __DIR__ . '/');|" install/cli_install.php
grep -q "^define('DIR_OPENCART', '$DIR/www/');" install/cli_install.php || exit 1
# The security popup of the dashboard asks to rename admin/ (a fixed name in a read-only image protects nothing, the module is
# behind the permissions of Apache2): that check only is removed (install/ and storage/ are out of the web root)
sed -i -e "s|^\t\tif (DIR_APPLICATION == \$path) {|\t\tif (false) {|" www/admin/controller/common/security.php
grep -q "if (false) {" www/admin/controller/common/security.php || exit 1
mv www/system/storage storage.bak
mv www/image image.bak
rm -f www/config-dist.php www/admin/config-dist.php www/php.ini
ln -sf /disk/admin/modules/opencart/config.php www/config.php
ln -sf /disk/admin/modules/opencart/admin-config.php www/admin/config.php
ln -sf /disk/admin/modules/opencart/image www/image
