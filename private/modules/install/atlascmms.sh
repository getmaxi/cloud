#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# api (spring boot) and web app (react, runtime-env-cra: the settings are written by the reset)
B=/home/ai/build/$MODULE
FILE=atlascmms-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/Grashjs/cmms/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
cd $B/api
# Its lombok doesn't know java 25
export JAVA_HOME=/usr/lib/jvm/java-21-openjdk-arm64
mvn -q -Dmaven.repo.local=/home/ai/build/cache/m2 clean package -DskipTests || exit 1
cd $B/frontend
# The prepare script of husky wants a git tree
jq 'del(.scripts.prepare)' package.json > package.json.new && mv package.json.new package.json
npm install --legacy-peer-deps || exit 1
CI=false NODE_OPTIONS=--max-old-space-size=4096 npm run build || exit 1
rm -rf $DIR
mkdir -p $DIR
cp $B/api/target/*.jar $DIR/ || exit 1
cp -a build $DIR/web
[ -f $DIR/web/index.html ] || exit 1
