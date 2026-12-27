#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# As docker/Dockerfile, with the ruby 3.4 of the ruby module and the libvips of Debian
apt-get -y install libpq-dev libvips-dev imagemagick libyaml-dev postgresql-17-pgvector
B=/home/ai/build/$MODULE
FILE=chatwoot-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/chatwoot/chatwoot/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export PATH=/usr/local/ruby-3.4/bin:$PATH RAILS_ENV=production NODE_OPTIONS=--max-old-space-size=4096
ruby -e 'print RUBY_VERSION' > .ruby-version
sed -i "s/^ruby .*/ruby '$(cat .ruby-version)'/" Gemfile
gem install bundler -v "$(grep -A1 'BUNDLED WITH' Gemfile.lock | tail -n 1 | tr -d ' ')" --no-document
bundle config set --local path vendor/bundle
bundle config set --local without 'development test'
bundle install -j 4 || exit 1
pnpm install || exit 1
mkdir -p log tmp
SECRET_KEY_BASE=precompile_placeholder RAILS_LOG_TO_STDOUT=enabled bundle exec rake assets:precompile || exit 1
rm -rf node_modules spec tmp log
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
echo "$VERSION" > $DIR/.git_sha
ln -sfn /disk/admin/modules/chatwoot/env $DIR/.env
ln -sfn /disk/admin/modules/chatwoot/tmp $DIR/tmp
ln -sfn /disk/admin/modules/chatwoot/log $DIR/log
ln -sfn /disk/admin/modules/chatwoot/storage $DIR/storage
[ -d $DIR/public/vite ] || exit 1
