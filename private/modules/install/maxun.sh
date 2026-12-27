#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The backend and the frontend have their own package.json. VITE_BACKEND_URL is a placeholder, replaced by the reset
apt-get -y install chromium
B=/home/ai/build/$MODULE
FILE=maxun-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/getmaxun/maxun/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
export PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1 NODE_OPTIONS=--max-old-space-size=4096
cp package.frontend.json package.json
npm install --legacy-peer-deps || exit 1
VITE_BACKEND_URL=http://VITE_BACKEND_URL_PLACEHOLDER VITE_PUBLIC_URL=http://VITE_PUBLIC_URL_PLACEHOLDER npm run build || exit 1
[ -d build ] && mv build web || mv dist web
rm -rf node_modules package-lock.json
cp package.backend.json package.json
npm install --legacy-peer-deps || exit 1
# Its AI by aiRouting (OPENAI_BASE_URL and one model) when a robot has no settings, its services on the box only, the chromium of the box
grep -rl "'https://api.openai.com/v1'" server/src | grep -v llm-endpoint.ts | xargs sed -i "s#|| 'https://api.openai.com/v1'#|| process.env.OPENAI_BASE_URL || 'https://api.openai.com/v1'#"
sed -i "s/openai: 'gpt-5.6-terra'/openai: process.env.OPENAI_MODEL || 'gpt-5.6-terra'/" server/src/utils/llm-models.ts
sed -i "s/listen(SERVER_PORT, '0.0.0.0'/listen(SERVER_PORT, '127.0.0.1'/" server/src/server.ts
sed -i -e "s/headless: true,/headless: true, executablePath: '\/usr\/bin\/chromium',/" -e "s/listen(BROWSER_HEALTH_PORT, ()/listen(BROWSER_HEALTH_PORT, '127.0.0.1', ()/" browser/server.ts
npm run build:server || exit 1
(cd browser && npm install && npm run build) || exit 1
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
rm -rf $DIR/server/logs
ln -s /disk/admin/modules/maxun/logs $DIR/server/logs
[ -f $DIR/web/index.html ] && [ -d $DIR/server/dist ] || exit 1
