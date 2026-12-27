#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

apt-get -y install libldap2-dev libsasl2-dev libpango-1.0-0 poppler-utils weasyprint
FILE=inventree-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/inventree/InvenTree/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $DIR
mkdir $DIR
tar -xzf $FILE -C $DIR --strip-components=1 || exit 1
cd $DIR
"$PIPSH" -f $DIR/env -v 3.12 -s
PIP_CONFIG_FILE=/dev/null $DIR/env/bin/pip install -r src/backend/requirements.txt || exit 1
# Not with the requirements, which have hashes
PIP_CONFIG_FILE=/dev/null $DIR/env/bin/pip install gunicorn "psycopg[binary]" || exit 1
cd /home/ai/build
WGET https://github.com/inventree/InvenTree/releases/download/${VERSION}/frontend-build.zip inventree-frontend-${VERSION}.zip
mkdir -p $DIR/src/backend/InvenTree/web/static/web
unzip -q -o inventree-frontend-${VERSION}.zip -d $DIR/src/backend/InvenTree/web/static/web || exit 1
