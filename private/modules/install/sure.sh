#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# As the Dockerfile, with the ruby 3.4 of the ruby module
apt-get -y install libpq-dev libvips-dev libyaml-dev
B=/home/ai/build/$MODULE
FILE=sure-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/we-promise/sure/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export PATH=/usr/local/ruby-3.4/bin:$PATH RAILS_ENV=production
ruby -e 'print RUBY_VERSION' > .ruby-version
gem install bundler --no-document
bundle config set --local path vendor/bundle
bundle config set --local without 'development test'
bundle install -j 4 || exit 1
SECRET_KEY_BASE_DUMMY=1 ./bin/rails assets:precompile || exit 1
rm -rf tmp log
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
ln -sfn /disk/admin/modules/sure/tmp $DIR/tmp
ln -sfn /disk/admin/modules/sure/log $DIR/log
ln -sfn /disk/admin/modules/sure/storage $DIR/storage
[ -d $DIR/public/assets ] || exit 1
