#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The ruby 4.0 of the image. The poster renderer (maplibre native) isn't installed
apt-get -y install libpq-dev libgeos-dev libgeos++-dev libyaml-dev postgresql-17-postgis-3
B=/home/ai/build/$MODULE
FILE=dawarich-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/Freika/dawarich/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export PATH=/usr/local/ruby-4.0/bin:$PATH RAILS_ENV=production
ruby -e 'print RUBY_VERSION' > .ruby-version
gem install bundler --no-document
bundle config set --local path vendor/bundle
bundle config set --local without 'development test'
bundle install -j 4 || exit 1
npm ci --no-audit --no-fund || exit 1
SECRET_KEY_BASE_DUMMY=1 bundle exec rake assets:precompile || exit 1
rm -rf node_modules tmp log
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
for D in tmp log storage; do
	ln -sfn /disk/admin/modules/dawarich/$D $DIR/$D
done
[ -d $DIR/public/assets ] || exit 1
