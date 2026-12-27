#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# go server with the web app in ui/build. It runs its own pg_dump, mysqldump, ... of each version (assets/tools)
[ -x /usr/local/bin/go ] || "$(dirname "$0")/golang.sh" || exit 1
B=/home/ai/build/$MODULE
FILE=databasus-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/databasus/databasus/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
cd $B/frontend
pnpm install --frozen-lockfile --ignore-scripts || exit 1
pnpm build || exit 1
cd $B/backend
# The port and address are not settings
sed -i 's/":4005"/"127.0.0.1:4005"/' internal/lib/config/load.go
rm -rf $DIR
mkdir -p $DIR/ui
export GOPATH=/home/ai/go GOFLAGS=-modcacherw CGO_ENABLED=0
go build -mod=readonly -o $DIR/databasus ./cmd/databasus || exit 1
go build -mod=readonly -trimpath -ldflags "-s -w" -o $DIR/databasus-sqlite-reader ./cmd/sqlite-reader || exit 1
cp -a $B/frontend/dist $DIR/ui/build
mkdir -p $DIR/assets/tools
cp -a $B/assets/tools/arm $DIR/assets/tools/
chmod +x $DIR/assets/tools/arm/*/*/bin/* $DIR/assets/tools/arm/mongodb/bin/*
# Its psql and pg_dump 18 and 19 want a newer libpq than the one of Debian (LD_LIBRARY_PATH of the service)
FILE=libpq5_19.0-1.pgdg13+1_arm64.deb
cd /home/ai/build
WGET https://apt.postgresql.org/pub/repos/apt/pool/main/p/postgresql-19/$FILE
rm -rf $B-libpq
dpkg-deb -x $FILE $B-libpq || exit 1
mkdir $DIR/lib
cp -a $B-libpq/usr/lib/aarch64-linux-gnu/libpq.so.5* $DIR/lib/
rm -rf $B-libpq
LD_LIBRARY_PATH=$DIR/lib $DIR/assets/tools/arm/postgresql/postgresql-19/bin/psql --version || exit 1
[ -f $DIR/ui/build/index.html ] || exit 1
