#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# No arm64 package of the server: libsearpc, seafile-server (C, and its go fileserver) and seahub (django) from their sources
SEARPC=v3.3-latest
SERVER=${VERSION}-server
apt-get -y install autoconf automake libtool valac libevent-dev libcurl4-openssl-dev libglib2.0-dev uuid-dev libsqlite3-dev libmysqlclient-dev libarchive-dev libjansson-dev libjwt-dev libhiredis-dev libargon2-dev libonig-dev
[ -x /usr/local/bin/go ] || "$(dirname "$0")/golang.sh" || exit 1
CLONE haiwen/libsearpc $SEARPC || exit 1
CLONE haiwen/libevhtp HEAD || exit 1
CLONE haiwen/seafile-server $SERVER || exit 1
CLONE haiwen/seahub $SERVER || exit 1
C=/home/ai/build/cache/clone
rm -rf $DIR
mkdir -p $DIR
export PKG_CONFIG_PATH=$DIR/lib/pkgconfig CPPFLAGS=-I$DIR/include LDFLAGS="-L$DIR/lib -Wl,-rpath,$DIR/lib" PATH=$DIR/bin:$PATH
cd $C/libsearpc
./autogen.sh && ./configure --prefix=$DIR && make && make install || exit 1
# The fork of seafile, linked statically
cd $C/libevhtp
rm -rf b && mkdir b && cd b
cmake -DCMAKE_INSTALL_PREFIX=$DIR -DCMAKE_POLICY_VERSION_MINIMUM=3.5 -DEVHTP_DISABLE_SSL=ON -DEVHTP_BUILD_SHARED=OFF .. && make && make install || exit 1
cd $C/seafile-server
# Its my_bool is a char, the one of libmysqlclient 8 a bool of the same size: only a warning
export CFLAGS="-g -O2 -Wno-error=incompatible-pointer-types"
./autogen.sh && ./configure --prefix=$DIR --disable-fuse && make && make install || exit 1
export GOPATH=/home/ai/go GOFLAGS=-modcacherw
(cd fileserver && CGO_ENABLED=0 go build -trimpath -ldflags "-s -w" -o $DIR/bin/fileserver .) || exit 1
(cd notification-server && CGO_ENABLED=0 go build -trimpath -ldflags "-s -w" -o $DIR/bin/notification-server .) || exit 1
cd $C/seahub/frontend
npm install --legacy-peer-deps || exit 1
CI=false NODE_OPTIONS=--max-old-space-size=4096 npm run build || exit 1
rsync -a --exclude node_modules $C/seahub $DIR/
"$PIPSH" -f $DIR/venv -v 3.12 -s
PIP_CONFIG_FILE=/dev/null $DIR/venv/bin/pip install -r $DIR/seahub/requirements.txt || exit 1
# The sources have the collected static files of an older frontend
cd $DIR/seahub
rm -rf media/assets
SEAFILE_CONF_DIR=/tmp CCNET_CONF_DIR=/tmp SEAFILE_CENTRAL_CONF_DIR=/tmp SEAFILE_RPC_PIPE_PATH=/tmp JWT_PRIVATE_KEY=build DJANGO_SETTINGS_MODULE=seahub.settings \
	PYTHONPATH=$(ls -d $DIR/lib/python3*/site-packages):$DIR/seahub:$DIR/seahub/thirdpart $DIR/venv/bin/python manage.py collectstatic --noinput -i admin -i termsandconditions || exit 1
grep -q "$(basename "$(ls frontend/build/frontend/static/js/runtime.*.js)")" media/assets/staticfiles.json || exit 1
[ -x $DIR/bin/seaf-server ] && [ -d $DIR/seahub/frontend/build ] || exit 1
