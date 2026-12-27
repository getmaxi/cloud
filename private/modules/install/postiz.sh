#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# As Dockerfile.dev: backend, orchestrator and frontend of the pnpm workspace. Its workflows need a Temporal server: the
# single binary of temporalio (sqlite) in $DIR/temporal
TEMPORAL=v1.33.0
B=/home/ai/build/$MODULE
FILE=postiz-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/gitroomhq/postiz-app/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export NODE_OPTIONS=--max-old-space-size=4096 NEXT_TELEMETRY_DISABLED=1 CI=true
pnpm install || exit 1
# Its texts by aiRouting (OPENAI_BASE_URL and one model), its services on the box only
grep -rl "gpt-6.2-sol" apps libraries --include=*.ts --exclude-dir=node_modules | xargs sed -i "s/'gpt-6.2-sol'/process.env.OPENAI_MODEL || 'gpt-6.2-sol'/"
# Its agent: the chat completions, not the responses API
sed -i "s/model: openai(process/model: openai.chat(process/" libraries/nestjs-libraries/src/chat/load.tools.service.ts
grep -q "openai.chat(process" libraries/nestjs-libraries/src/chat/load.tools.service.ts || exit 1
sed -i 's/app.listen(port)/app.listen(port, "127.0.0.1")/' apps/backend/src/main.ts apps/orchestrator/src/main.ts
pnpm run build || exit 1
rm -rf apps/frontend/.next/cache
mkdir apps/frontend/.next/cache
# The tables, for the reset
node_modules/.bin/prisma migrate diff --from-empty --to-schema-datamodel libraries/nestjs-libraries/src/database/prisma/schema.prisma --script > schema.sql || exit 1
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
cd /home/ai/build
FILE=temporal_${TEMPORAL#v}_linux_arm64.tar.gz
WGET https://github.com/temporalio/temporal/releases/download/${TEMPORAL}/$FILE
mkdir -p $DIR/temporal
tar -xzf $FILE -C $DIR/temporal || exit 1
[ -d $DIR/apps/backend/dist ] && [ -d $DIR/apps/frontend/.next ] || exit 1
