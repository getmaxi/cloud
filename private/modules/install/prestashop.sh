#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=prestashop-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/PrestaShop/PrestaShop/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export NODE_OPTIONS=--max-old-space-size=4096
COMPOSER_ALLOW_SUPERUSER=1 composer install --no-dev --prefer-dist --no-interaction || exit 1
make assets || exit 1
find . -name node_modules -type d -prune -exec rm -rf {} +
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
# The language pack is shipped: the installer of the reset must not download it
curl -sfL -o $DIR/translations/sf-en-US.zip https://i18n.prestashop-project.org/translations/${VERSION}/en-US/en-US.zip || exit 1
sed -i "s#^\t* *// 3 attempts to download the language pack#if (defined('PS_INSTALLATION_IN_PROGRESS') \&\& is_file(\$file)) return true;\n&#" $DIR/classes/Language.php
grep -q "PS_INSTALLATION_IN_PROGRESS') && is_file" $DIR/classes/Language.php || exit 1
# No exchange rates from the internet during the reset either
sed -i "/public static function refreshCurrencies()/,/{/ s#{#{\n\t\tif (defined('PS_INSTALLATION_IN_PROGRESS')) return '';#" $DIR/classes/Currency.php
[ -f $DIR/index.php ] && [ -d $DIR/vendor ] || exit 1
