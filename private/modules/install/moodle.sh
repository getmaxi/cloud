#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The release archive (vendor included). Since Moodle 5.1 the web root is public/, config.php stays one level up: a link to the
# config written by the reset in /disk (it requires lib/setup.php by its absolute path, __DIR__ of a link is its target's)
BRANCH=$(echo $VERSION | awk -F. '{printf "stable%d%02d", $1, $2}')
FILE=moodle-${VERSION}.tgz
cd /home/ai/build
WGET https://packaging.moodle.org/${BRANCH}/$FILE
rm -rf $DIR
mkdir -p $DIR
tar -xzf $FILE -C $DIR --strip-components=1 || exit 1
cd $DIR
# Development files only (tests of the plugins stay: some plugins load classes from them)
rm -rf .github node_modules Gruntfile.js jest.config.js npm-shrinkwrap.json package.json phpcs.xml.dist phpunit.xml.dist tsconfig*.json
ln -sf /disk/admin/modules/moodle/config.php $DIR/config.php
[ -f $DIR/public/index.php ] || exit 1
