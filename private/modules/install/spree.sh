#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# As spree-image-build of the base image (spree/spree docker/base): the Rails app of spree-starter with the ruby 4.0 of the ruby
# module, the admin dashboard and the seller panel (vite builds of the templates of @spree/cli), the assets. tmp/, log/ and
# storage/ are linked to /disk/admin/modules/spree
apt-get -y install libvips42t64 libpq-dev postgresql-client libyaml-dev libjemalloc2
export PATH=/usr/local/ruby-4.0/bin:$PATH
export RAILS_ENV=production
CLIVERSION=3.9.2
FILE=spree-starter-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/spree/spree-starter/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf /home/ai/build/$MODULE /home/ai/build/$MODULE-cli
mkdir -p /home/ai/build/$MODULE /home/ai/build/$MODULE-cli
tar -xzf $FILE -C /home/ai/build/$MODULE --strip-components=1
cd /home/ai/build/$MODULE
gem install bundler -v "$(grep -A1 'BUNDLED WITH' Gemfile.lock | tail -n 1 | tr -d ' ')" --no-document
bundle config set --local deployment true
bundle config set --local without development:test
bundle install -j 4 || exit 1

# The two frontends, built with the pnpm of their packageManager
P=/home/ai/build/cache/pnpm-12.26.0
[ -x $P/node_modules/.bin/pnpm ] || (cd /home/ai/build && npm install --prefix $P --no-save pnpm@12.26.0) || exit 1
(cd /home/ai/build/$MODULE-cli && npm pack "@spree/cli@${CLIVERSION}" && tar -xzf spree-cli-${CLIVERSION}.tgz) || exit 1
for F in dashboard-starter:/dashboard/:dashboard seller-dashboard-starter:/sellers/:seller-dashboard; do
	T=${F%%:*}
	B=$(echo $F | cut -d: -f2)
	O=${F##*:}
	W=/home/ai/build/$MODULE-cli/$T
	cp -R /home/ai/build/$MODULE-cli/package/dist/templates/$T $W
	(cd $W && CI=true $P/node_modules/.bin/pnpm install && VITE_BASE_PATH=$B $P/node_modules/.bin/pnpm build) || exit 1
	rm -rf $O
	mkdir -p $O
	cp -R $W/dist/. $O/
done
bundle exec bootsnap precompile --gemfile app/ lib/
SECRET_KEY_BASE_DUMMY=1 ./bin/rails assets:precompile || exit 1
[ -f dashboard/index.html ] && [ -f seller-dashboard/index.html ] || exit 1
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude /spec --exclude /tmp --exclude /log --exclude /storage --exclude /.github ./ $DIR/
ln -sf /disk/admin/modules/spree/tmp $DIR/tmp
ln -sf /disk/admin/modules/spree/log $DIR/log
ln -sf /disk/admin/modules/spree/storage $DIR/storage
cd /home/ai/build
rm -rf /home/ai/build/$MODULE /home/ai/build/$MODULE-cli $FILE
