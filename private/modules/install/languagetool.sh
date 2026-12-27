#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The standalone archive isn't published any more: maven build of the server
B=/home/ai/build/$MODULE
FILE=languagetool-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/languagetool-org/languagetool/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
# repo.languagetool.org doesn't answer: 2 min of timeout per artifact, all are on Maven Central
sed -i 's|https://repo.languagetool.org/artifactory/[a-z-]*/|https://repo.maven.apache.org/maven2/|' pom.xml
# The build reads the commit and its date from git
git init -q && git add pom.xml && git -c user.name=maxi -c user.email=maxi@localhost commit -q -m ${VERSION} || exit 1
# Its lombok doesn't know java 25
export JAVA_HOME=/usr/lib/jvm/java-21-openjdk-arm64
mvn -q -Dmaven.repo.local=/home/ai/build/cache/m2 -pl languagetool-standalone -am -DskipTests package || exit 1
rm -rf $DIR
mkdir -p $DIR
cp -a languagetool-standalone/target/LanguageTool-*/LanguageTool-*/. $DIR/ || exit 1
[ -f $DIR/languagetool-server.jar ] || exit 1
