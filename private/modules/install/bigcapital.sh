#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=bigcapital-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/bigcapitalhq/bigcapital/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export SHARP_IGNORE_GLOBAL_LIBVIPS=1 NODE_OPTIONS=--max-old-space-size=6144 CI=true HUSKY=0 npm_config_engine_strict=false
# Only the install scripts of its allowBuilds run: the others are no error. sharp: for the pictures, its library is fetched by its script
sed -i 's/^allowBuilds:$/&\n  sharp: true/' pnpm-workspace.yaml
grep -q "^  sharp: true" pnpm-workspace.yaml || exit 1
pnpm install --frozen-lockfile --config.strict-dep-builds=false || exit 1
sed -i "s/listen(process.env.PORT ?? 3000)/listen(process.env.PORT ?? 3000, '127.0.0.1')/" packages/server/src/main.ts
# The proxy of the box has the chat completions, not the responses API
sed -i "s/return provider(/return provider.chat(/" packages/server/src/modules/AiAssistant/providers/ai-model.provider.ts
# The local mail server: no user, no TLS (its certificate isn't the one of 127.0.0.1)
sed -i "s/secure: configService.get('mail.secure'),/ignoreTLS: !configService.get('mail.secure'), &/" packages/server/src/modules/Mail/Mail.module.ts
grep -q "ignoreTLS" packages/server/src/modules/Mail/Mail.module.ts || exit 1
pnpm run build || exit 1
(cd packages/server && node -e 'require("sharp")') || exit 1
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
# Its page: the starting page while its server is hibernated
[ -d $DIR/packages/server/dist ] || exit 1
