#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset lago##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD="$(pwgen -s -c -n 15 1)_"
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/lago
M=/usr/local/modules/lago
PORT=8254

systemctl stop lagoclock.service lagoworker.service lago.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS lagodb;
DROP USER IF EXISTS lagouser;
CREATE USER lagouser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE lagodb OWNER lagouser;
\c lagodb
CREATE SCHEMA lago AUTHORIZATION lagouser;
\q
EOF2
redis-cli -n 15 flushdb > /dev/null

rm -rf $D
mkdir -p $D/tmp $D/log $D/storage
# The jwt of the sessions are signed with this key (scripts/generate.rsa.sh)
openssl genpkey -algorithm RSA -out $D/private.pem 2> /dev/null
# As the docker-compose.yml of lago: no Kafka nor ClickHouse, PDF by the gotenberg module, no Segment tracking, no sign-up (one
# organization, made below). Mails through the local postfix. SSL assumed, the front calls the API on its own origin. Tables in
# the schema lago: the migrations run instead of db/structure.sql, which requires pg_partman (database.yml)
cat > $D/env << EOF2
DATABASE_URL=postgresql://lagouser:${DBPASS}@127.0.0.1:5432/lagodb
POSTGRES_SCHEMA=lago
REDIS_URL=redis://127.0.0.1:6379/15
SECRET_KEY_BASE=$(pwgen -s 128 1)
LAGO_RSA_PRIVATE_KEY=$(base64 -w 0 $D/private.pem)
LAGO_ENCRYPTION_PRIMARY_KEY=$(pwgen -s 32 1)
LAGO_ENCRYPTION_DETERMINISTIC_KEY=$(pwgen -s 32 1)
LAGO_ENCRYPTION_KEY_DERIVATION_SALT=$(pwgen -s 32 1)
LAGO_API_URL=https://lago.${PRIMARY}
LAGO_FRONT_URL=https://lago.${PRIMARY}
RAILS_LOG_TO_STDOUT=true
LAGO_SIDEKIQ_WEB=false
LAGO_DISABLE_SEGMENT=true
LAGO_DISABLE_SIGNUP=true
LAGO_PDF_URL=http://127.0.0.1:8255
LAGO_FROM_EMAIL=lago@${PRIMARY}
LAGO_SMTP_ADDRESS=127.0.0.1
LAGO_SMTP_PORT=25
LAGO_SMTP_DOMAIN=${PRIMARY}
LAGO_SMTP_AUTHENTICATION=none
EOF2
rm -f $D/private.pem
chmod 600 $D/env
# The runtime config of the front (.env.sh of the lago-front image)
cat > $D/env-config.js << EOF2
window.API_URL = window.location.origin
window.LAGO_DOMAIN = ""
window.APP_ENV = "production"
window.LAGO_OAUTH_PROXY_URL = "https://proxy.getlago.com"
window.LAGO_DISABLE_SIGNUP = "true"
window.LAGO_SELF_SERVE_ENABLED = ""
window.LAGO_US_FRONT_URL = ""
window.LAGO_EU_FRONT_URL = ""
window.LAGO_RECAPTCHA_SITE_KEY = ""
window.LAGO_BILLING_ACCOUNTS_URL = ""
window.SENTRY_DSN = ""
window.LAGO_DISABLE_PDF_GENERATION = "false"
window.LAGO_SUPERSET_URL = ""
EOF2
chown -R admin:admin $D

# Tables, roles and the organization with its admin (scripts/migrate.sh and signup:seed_organization of the image)
cd $M/api
set -a
. $D/env
set +a
export PATH=/usr/local/ruby-4.0/bin:$PATH HOME=$D RAILS_ENV=production BUNDLE_DEPLOYMENT=1 LAGO_CREATE_ORG=true LAGO_ORG_USER_EMAIL="${EMAIL}" LAGO_ORG_USER_PASSWORD="${PASSWD}" LAGO_ORG_NAME="${CLOUDNAME}"
sudo -u admin --preserve-env=PATH,HOME,RAILS_ENV,BUNDLE_DEPLOYMENT,DATABASE_URL,POSTGRES_SCHEMA,REDIS_URL,SECRET_KEY_BASE,LAGO_RSA_PRIVATE_KEY,LAGO_ENCRYPTION_PRIMARY_KEY,LAGO_ENCRYPTION_DETERMINISTIC_KEY,LAGO_ENCRYPTION_KEY_DERIVATION_SALT,LAGO_API_URL,LAGO_FRONT_URL,LAGO_DISABLE_SEGMENT,LAGO_CREATE_ORG,LAGO_ORG_USER_EMAIL,LAGO_ORG_USER_PASSWORD,LAGO_ORG_NAME \
	sh -c "bin/rails db:migrate && bin/rails roles:seed_predefined && bin/rails signup:seed_organization" > /tmp/reset-lago-${DATE}.log 2>&1 || echo "lago: database failed, see /tmp/reset-lago-${DATE}.log"
unset LAGO_ORG_USER_PASSWORD
# Migrated at this version (lago.service migrates again after an update of the module)
cp $M/api/LAGO_VERSION $D/migrated
chown admin:admin $D/migrated
systemctl reset-failed lago.service lagoworker.service lagoclock.service 2> /dev/null
systemctl start lago.service lagoworker.service lagoclock.service
systemctl enable lago.service lagoworker.service lagoclock.service
for I in $(seq 120); do
	[ "$(curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/health)" = "200" ] && break
	[ $I -eq 120 ] && echo "lago: no answer on ${PORT}"
	sleep 2
done

echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"lagodb\", \"dbuser\":\"lagouser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/lago.json
chown admin:admin /disk/admin/modules/_config_/lago.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
