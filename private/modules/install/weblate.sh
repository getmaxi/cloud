#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

apt-get -y install libpango-1.0-0 gir1.2-pango-1.0 libgirepository-2.0-dev libcairo2-dev libacl1-dev libxmlsec1-dev libpq-dev gettext git
cd /home/ai
"$PIPSH" -f $DIR -s
PIP_CONFIG_FILE=/dev/null $DIR/bin/pip install "weblate[postgres]==${VERSION}" gunicorn django-zxcvbn-password-validator || exit 1
# collectstatic stops at the source maps named by scripts and styles but not in the packages
grep -rl "sourceMappingURL=" $DIR/lib/python3.*/site-packages/*/static | xargs sed -i 's/sourceMappingURL=//'
[ -x $DIR/bin/weblate ] || exit 1
