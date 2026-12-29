#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=claper-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/ClaperCo/Claper/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export MIX_ENV=prod HEX_HOME=/home/ai/build/cache/hex MIX_HOME=/home/ai/build/cache/mix
# It reads the settings of accounts.google.com at each start and stops without network: try again later instead
sed -i 's/%{issuer: oidc_config\[:issuer\], name: Claper.OidcProviderConfig}/%{issuer: oidc_config[:issuer], name: Claper.OidcProviderConfig, backoff_type: :random_exponential}/' lib/claper/application.ex
grep -q backoff_type lib/claper/application.ex || exit 1
mix local.hex --force && mix local.rebar --force || exit 1
mix deps.get --only prod || exit 1
# Its download of dart-sass refuses the certificates of github, whose chain is longer now
sed -i 's/depth: 2,/depth: 4,/' deps/dart_sass/lib/dart_sass.ex
grep -q "depth: 4," deps/dart_sass/lib/dart_sass.ex || exit 1
mix deps.compile || exit 1
(cd assets && npm install) || exit 1
TAILWIND || exit 1
mix compile && mix assets.deploy && mix release --overwrite || exit 1
rm -rf $DIR
cp -a _build/prod/rel/claper $DIR
# Its cluster port listens on all the addresses
sed -i 's/^export RELEASE_DISTRIBUTION=sname/export RELEASE_DISTRIBUTION=none/' $DIR/releases/*/env.sh
[ -x $DIR/bin/claper ] || exit 1
