#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The release archive in $DIR and its python venv; the upstream installer (puppet: nginx, supervisor, its own PostgreSQL and
# the users of the system) can't be used on a shared box. Needs memcached and rabbitmq besides PostgreSQL and Redis
apt-get -y install memcached rabbitmq-server libldap2-dev libsasl2-dev libxmlsec1-dev libpq-dev libmagic1 libvips-dev hunspell-en-us gettext
systemctl disable --now memcached rabbitmq-server 2> /dev/null
cd /home/ai/build
FILE=zulip-server-${VERSION}.tar.gz
WGET https://github.com/zulip/zulip/releases/download/${VERSION}/$FILE
rm -rf $DIR
mkdir -p $DIR
tar -xzf $FILE -C $DIR --strip-components=1 || exit 1
cd /home/ai/build
WGET https://github.com/astral-sh/uv/releases/download/0.13.4/uv-aarch64-unknown-linux-gnu.tar.gz uv-0.13.4-aarch64.tar.gz
mkdir -p /home/ai/build/cache/bin
tar -xzf uv-0.13.4-aarch64.tar.gz -C /home/ai/build/cache/bin --strip-components=1
export PATH=/home/ai/build/cache/bin:$PATH UV_CACHE_DIR=/home/ai/build/cache/uv UV_LINK_MODE=copy UV_PYTHON_DOWNLOADS=0
cd $DIR
uv sync --frozen --no-default-groups --group prod --python /usr/bin/python3 || uv sync --frozen --no-dev --python /usr/bin/python3 || exit 1
[ -x $DIR/.venv/bin/python ] && [ -d $DIR/prod-static ] || exit 1
