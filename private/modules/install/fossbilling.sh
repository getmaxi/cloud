#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The release archive (vendor included). What FOSSBilling writes is in /disk/admin/modules/fossbilling: config.php, data/ (cache,
# logs, uploads), the settings of the huraga theme and install/ (its installer deletes itself: the reset copies it there, runs
# it and removes it)
FILE=FOSSBilling-${VERSION}.zip
cd /home/ai/build
WGET https://github.com/FOSSBilling/FOSSBilling/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
unzip -q -d $DIR $FILE || exit 1
cd $DIR
[ -f .htaccess ] || exit 1
mv install install.bak
# Run from the link install/ of /disk, where __DIR__ is the link's target
sed -i -e "s|^define('PATH_ROOT', dirname(__DIR__));|define('PATH_ROOT', '$DIR');|" install.bak/install.php
grep -q "^define('PATH_ROOT', '$DIR');" install.bak/install.php || exit 1
mv data data.bak
ln -sf /disk/admin/modules/fossbilling/install install
ln -sf /disk/admin/modules/fossbilling/data data
ln -sf /disk/admin/modules/fossbilling/config.php config.php
ln -sf /disk/admin/modules/fossbilling/huraga-settings.json themes/huraga/config/settings_data.json
