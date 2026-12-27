#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# A frappe bench (python 3.14, node 24) with the erpnext app; its sites are on /disk. frappehr adds the hrms app to it
apt-get -y install libffi-dev libssl-dev xvfb libfontconfig1 cron
FRAPPE=version-16
cd /home/ai/build
WGET https://github.com/astral-sh/uv/releases/download/0.13.4/uv-aarch64-unknown-linux-gnu.tar.gz uv-0.13.4-aarch64.tar.gz
mkdir -p /home/ai/build/cache/bin
tar -xzf uv-0.13.4-aarch64.tar.gz -C /home/ai/build/cache/bin --strip-components=1
export PATH=/home/ai/build/cache/bin:$PATH UV_CACHE_DIR=/home/ai/build/cache/uv UV_LINK_MODE=copy UV_PYTHON_DOWNLOADS=0
rm -rf $DIR $DIR-cli
/usr/local/bin/python3.14 -m venv $DIR-cli
PIP_CONFIG_FILE=/dev/null $DIR-cli/bin/pip install frappe-bench || exit 1
# bench refuses to run as root: as the user ai, with its own caches, then the tree goes back to root
CACHE=/home/ai/build/cache/bench
mkdir -p $DIR $CACHE
chown ai:ai $DIR $CACHE
asAi() {
	runuser -u ai -- env PATH="$DIR-cli/bin:$PATH" XDG_CACHE_HOME=$CACHE UV_CACHE_DIR=$CACHE/uv npm_config_cache=$CACHE/npm PIP_CONFIG_FILE=/dev/null NODE_OPTIONS=--max-old-space-size=4096 "$@"
}
cd $DIR
asAi bench init --ignore-exist --frappe-branch $FRAPPE --python /usr/local/bin/python3.14 --skip-redis-config-generation --no-procfile --no-backups $DIR || exit 1
asAi bench get-app --branch $VERSION erpnext https://github.com/frappe/erpnext || exit 1
chown -R root:root $DIR
mv $DIR-cli $DIR/cli
# The scripts of the venv have its first path
sed -i "1s#$DIR-cli/#$DIR/cli/#" $(grep -Il "^#!$DIR-cli" $DIR/cli/bin/*)
mv sites sites.bak
ln -sf /disk/admin/modules/erpnext/sites sites
# The scheduler writes its lock there
rm -rf config
ln -s /disk/admin/modules/erpnext/config config
[ -d $DIR/apps/erpnext/erpnext ] && [ -d $DIR/sites.bak/assets ] || exit 1
