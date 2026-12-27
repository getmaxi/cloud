#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

apt-get -y install libpq-dev libimlib2-dev libyaml-dev shared-mime-info
B=/home/ai/build/$MODULE
FILE=zammad-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/zammad/zammad/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export PATH=/usr/local/ruby-3.4/bin:$PATH RAILS_ENV=production NODE_OPTIONS=--max-old-space-size=4096
ruby -e 'print RUBY_VERSION' > .ruby-version
sed -i "s/^ruby .*/ruby '$(cat .ruby-version)'/" Gemfile
gem install bundler --no-document
bundle config set --local path vendor/bundle
bundle config set --local without 'test development mysql'
bundle install -j 4 || exit 1
pnpm install --frozen-lockfile || exit 1
ZAMMAD_SAFE_MODE=1 DATABASE_URL=postgresql://zammad:/zammad bundle exec rake assets:precompile || exit 1
rm -rf node_modules tmp log
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
for D in tmp log storage; do
	ln -sfn /disk/admin/modules/zammad/$D $DIR/$D
done
ln -sfn /disk/admin/modules/zammad/database.yml $DIR/config/database.yml
[ -d $DIR/public/assets ] || exit 1
