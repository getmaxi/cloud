#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The hrms app in the bench of the erpnext module
BENCH=$(dirname $DIR)/erpnext
[ -d $BENCH/apps/erpnext ] || exit 1
cd $BENCH
# Rest of a previous install
rm -rf "${BENCH:?}"/apps/hrms
# The build of the assets needs a real sites folder: the one of the bench is a link to /disk
rm -f sites
mv sites.bak sites
# So is config, and bench wants config/pids
rm -rf config
mkdir -p config/pids
# bench refuses to run as root, see erpnext
CACHE=/home/ai/build/cache/bench
chown -R ai:ai $BENCH
runuser -u ai -- env PATH="$BENCH/cli/bin:/home/ai/build/cache/bin:$PATH" XDG_CACHE_HOME=$CACHE UV_CACHE_DIR=$CACHE/uv npm_config_cache=$CACHE/npm PIP_CONFIG_FILE=/dev/null NODE_OPTIONS=--max-old-space-size=4096 \
	$BENCH/cli/bin/python $BENCH/cli/bin/bench get-app --branch $VERSION hrms https://github.com/frappe/hrms
RC=$?
chown -R root:root $BENCH
mv sites sites.bak
ln -sf /disk/admin/modules/erpnext/sites sites
rm -rf config
ln -s /disk/admin/modules/erpnext/config config
[ $RC = 0 ] || exit 1
# A number isn't a condition for PostgreSQL
sed -i -e "s/((advance.return_amount) &/((advance.return_amount > 0) \&/" -e "s/(advance.claimed_amount & advance.return_amount)/((advance.claimed_amount > 0) \& (advance.return_amount > 0))/" $BENCH/apps/hrms/hrms/patches/post_install/update_employee_advance_status.py
rm -rf $DIR
ln -sfn $BENCH/apps/hrms $DIR
[ -d $DIR/hrms ] || exit 1
