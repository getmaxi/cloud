#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset chatwoot##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD="$(pwgen -s -c -n 15 1)_"
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/chatwoot
M=/usr/local/modules/chatwoot
PORT=8364

systemctl stop chatwootworker.service chatwoot.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS chatwootdb;
DROP USER IF EXISTS chatwootuser;
CREATE USER chatwootuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE chatwootdb OWNER chatwootuser;
\q
EOF2
su postgres -c "psql -q -d chatwootdb" << EOF2
CREATE EXTENSION IF NOT EXISTS pg_stat_statements;
CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS vector;
EOF2
redis-cli -n 26 flushdb > /dev/null
rm -rf $D
mkdir -p $D/tmp $D/log $D/storage
cat > $D/env << EOF2
RAILS_ENV=production
NODE_ENV=production
INSTALLATION_ENV=linux_script
HOME=$D
PORT=${PORT}
SECRET_KEY_BASE=$(openssl rand -hex 64)
FRONTEND_URL=https://chatwoot.${PRIMARY}
FORCE_SSL=false
ENABLE_ACCOUNT_SIGNUP=false
REDIS_URL=redis://127.0.0.1:6379/26
POSTGRES_HOST=127.0.0.1
POSTGRES_USERNAME=chatwootuser
POSTGRES_PASSWORD=${DBPASS}
POSTGRES_DATABASE=chatwootdb
RAILS_MAX_THREADS=5
WEB_CONCURRENCY=0
RAILS_LOG_TO_STDOUT=true
RAILS_SERVE_STATIC_FILES=true
ACTIVE_STORAGE_SERVICE=local
DISABLE_TELEMETRY=true
SIDEKIQ_ALIVE_HOST=127.0.0.1
MAILER_SENDER_EMAIL=chatwoot@${PRIMARY}
SMTP_ADDRESS=127.0.0.1
SMTP_PORT=25
SMTP_DOMAIN=${PRIMARY}
SMTP_ENABLE_STARTTLS_AUTO=false
SMTP_OPENSSL_VERIFY_MODE=none
EOF2
chmod 600 $D/env
chown -R admin:admin $D
# As its onboarding page: one account and its super admin
cat > $D/admin.rb << EOF2
account = Account.create!(name: "${CLOUDNAME}")
user = User.new(name: "${CLOUDNAME}", email: "${EMAIL}", password: "${PASSWD}", type: "SuperAdmin")
user.skip_confirmation!
user.save!
AccountUser.create!(account: account, user: user, role: :administrator)
Redis::Alfred.delete(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING)
EOF2
chown admin:admin $D/admin.rb
su admin -c "cd $M && export PATH=/usr/local/ruby-3.4/bin:\$PATH && set -a && . $D/env && bundle exec rails db:chatwoot_prepare && bundle exec rails runner $D/admin.rb" > $D/install.log 2>&1 || echo "chatwoot: admin account failed, see $D/install.log"
rm $D/admin.rb
systemctl reset-failed chatwoot.service 2> /dev/null
systemctl start chatwoot.service
systemctl enable chatwoot.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/app/login | grep -qE "200" && break
	[ $I -eq 120 ] && echo "chatwoot: no answer on ${PORT}"
	sleep 1
done
systemctl start chatwootworker.service
systemctl enable chatwootworker.service
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"chatwootdb\", \"dbuser\":\"chatwootuser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/chatwoot.json
chown admin:admin /disk/admin/modules/_config_/chatwoot.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
