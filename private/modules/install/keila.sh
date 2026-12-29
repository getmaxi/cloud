#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The elixir of apt is too old. Only for the build: the release has its own
ELIXIR=1.20.4
B=/home/ai/build/$MODULE
FILE=keila-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/pentacent/keila/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
WGET https://github.com/elixir-lang/elixir/releases/download/v${ELIXIR}/elixir-otp-27.zip elixir-${ELIXIR}-otp-27.zip
unzip -q elixir-${ELIXIR}-otp-27.zip -d $B/elixir || exit 1
export PATH=$B/elixir/bin:$PATH
export MIX_ENV=prod HEX_HOME=/home/ai/build/cache/hex MIX_HOME=/home/ai/build/cache/mix
mix local.hex --force && mix local.rebar --force || exit 1
mix deps.get && mix deps.compile || exit 1
npm ci --prefix ./assets || exit 1
mix deps.clean mime --build
TAILWIND || exit 1
mix assets.deploy && mix release --overwrite || exit 1
rm -rf $DIR
cp -a _build/prod/rel/keila $DIR
# It listens on all the addresses
sed -i 's/http: \[port: port\]/http: [ip: {127, 0, 0, 1}, port: port]/' $DIR/releases/*/runtime.exs
# It downloads the time zones there, again and again when it can't
TZ=$(ls -d $DIR/lib/tz-*)
mv $TZ/priv $TZ/priv.bak
ln -s /disk/admin/modules/keila/tz $TZ/priv
[ -x $DIR/bin/keila ] || exit 1
