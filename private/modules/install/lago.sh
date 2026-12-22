#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# As the images of lago-api and lago-front, natively: the Rails API with the ruby 4.0 of the ruby module ($DIR/api, gems in
# vendor/bundle, lago-expression built with cargo), the React front built by vite ($DIR/front, served by Apache2). No Kafka nor
# ClickHouse (events in PostgreSQL). PDF by the gotenberg module (Chromium variant)
apt-get -y install libpq-dev postgresql-client libyaml-dev libjemalloc2 cargo libclang-dev
export PATH=/usr/local/ruby-4.0/bin:$PATH
export RAILS_ENV=production
cd /home/ai/build
WGET https://github.com/getlago/lago-api/archive/refs/tags/${VERSION}.tar.gz lago-api-${VERSION}.tar.gz
WGET https://github.com/getlago/lago-front/archive/refs/tags/${VERSION}.tar.gz lago-front-${VERSION}.tar.gz
rm -rf /home/ai/build/$MODULE
mkdir -p /home/ai/build/$MODULE/api /home/ai/build/$MODULE/front
tar -xzf lago-api-${VERSION}.tar.gz -C /home/ai/build/$MODULE/api --strip-components=1 || exit 1
tar -xzf lago-front-${VERSION}.tar.gz -C /home/ai/build/$MODULE/front --strip-components=1 || exit 1

cd /home/ai/build/$MODULE/api
gem install bundler -v "$(grep -A1 'BUNDLED WITH' Gemfile.lock | tail -n 1 | tr -d ' ')" --no-document
bundle config set --local deployment true
bundle config set --local without development:test
bundle config set --local build.nokogiri --use-system-libraries
bundle install -j 4 || exit 1
echo "$VERSION" > LAGO_VERSION
# Single-mode puma closes the (unused) Kafka producer in its SIGTERM trap, where Mutex#synchronize raises: every stop exited 1
# (failed unit, OnFailure). Closed from a thread, allowed in a trap
sed -i 's|^    ::Karafka.producer.close$|    Thread.new { ::Karafka.producer.close }.join|' config/puma.rb
grep -q "Thread.new { ::Karafka.producer.close }.join" config/puma.rb || exit 1

cd /home/ai/build/$MODULE/front
PNPMV=$(jq -r .packageManager package.json | sed "s/^pnpm@//; s/+.*//")
P=/home/ai/build/cache/pnpm-$PNPMV
[ -x $P/node_modules/.bin/pnpm ] || (cd /home/ai/build && npm install --prefix $P --no-save pnpm@$PNPMV) || exit 1
CI=true $P/node_modules/.bin/pnpm install --frozen-lockfile --ignore-scripts || exit 1
APP_VERSION=$VERSION NODE_OPTIONS=--max-old-space-size=4096 $P/node_modules/.bin/pnpm build || exit 1
[ -f dist/index.html ] || exit 1

rm -rf $DIR
mkdir -p $DIR
cd /home/ai/build/$MODULE/api
rsync -a --exclude /spec --exclude /tmp --exclude /log --exclude /storage --exclude /.github --exclude /.git ./ $DIR/api/
cp -a /home/ai/build/$MODULE/front/dist $DIR/front
cp /home/ai/build/$MODULE/front/LICENSE $DIR/front/
# Written by the reset: the runtime config of the front (.env.sh of its image), the data of the API
ln -sf /disk/admin/modules/lago/env-config.js $DIR/front/env-config.js
ln -sf /disk/admin/modules/lago/tmp $DIR/api/tmp
ln -sf /disk/admin/modules/lago/log $DIR/api/log
ln -sf /disk/admin/modules/lago/storage $DIR/api/storage
cd /home/ai/build
rm -rf /home/ai/build/$MODULE lago-api-${VERSION}.tar.gz lago-front-${VERSION}.tar.gz
