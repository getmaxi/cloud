#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset sure##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
AITOKEN="sure.$(pwgen -s 32 1)"
D=/disk/admin/modules/sure
M=/usr/local/modules/sure
PORT=8363

systemctl stop sureworker.service sure.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS suredb;
DROP USER IF EXISTS sureuser;
CREATE USER sureuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE suredb OWNER sureuser;
\q
EOF2
su postgres -c "psql -q -d suredb" << EOF2
CREATE EXTENSION IF NOT EXISTS pgcrypto;
EOF2
redis-cli -n 25 flushdb > /dev/null
rm -rf $D
mkdir -p $D/tmp $D/log $D/storage
cat > $D/env << EOF2
RAILS_ENV=production
HOME=$D
BINDING=127.0.0.1
PORT=${PORT}
SELF_HOSTED=true
ONBOARDING_STATE=closed
SECRET_KEY_BASE=$(openssl rand -hex 64)
DB_HOST=127.0.0.1
DB_PORT=5432
POSTGRES_USER=sureuser
POSTGRES_PASSWORD=${DBPASS}
POSTGRES_DB=suredb
REDIS_URL=redis://127.0.0.1:6379/25
APP_DOMAIN=sure.${PRIMARY}
RAILS_FORCE_SSL=false
RAILS_ASSUME_SSL=true
RAILS_MAX_THREADS=3
WEB_CONCURRENCY=0
SMTP_ADDRESS=127.0.0.1
SMTP_PORT=25
SMTP_TLS_ENABLED=false
EMAIL_SENDER=sure@${PRIMARY}
OPENAI_URI_BASE=http://127.0.0.1:8093/v1
OPENAI_ACCESS_TOKEN=${AITOKEN}
OPENAI_MODEL=_chat_
OPENAI_SUPPORTS_RESPONSES_ENDPOINT=false
EOF2
chmod 600 $D/env
chown -R admin:admin $D
cat > $D/admin.rb << EOF2
family = Family.create!(name: "${CLOUDNAME}")
User.create!(family: family, first_name: "${CLOUDNAME}", email: "${EMAIL}", password: "${PASSWD}", role: "super_admin")
EOF2
chown admin:admin $D/admin.rb
su admin -c "cd $M && export PATH=/usr/local/ruby-3.4/bin:\$PATH && set -a && . $D/env && bundle exec rails db:prepare && bundle exec rails runner $D/admin.rb" > $D/install.log 2>&1 || echo "sure: admin account failed, see $D/install.log"
rm $D/admin.rb
systemctl reset-failed sure.service 2> /dev/null
systemctl start sure.service
systemctl enable sure.service
for I in $(seq 90); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/sessions/new | grep -qE "200" && break
	[ $I -eq 90 ] && echo "sure: no answer on ${PORT}"
	sleep 1
done
# Its first screens, answered
su postgres -c "psql -q -d suredb" << EOF2 || echo "sure: first screens failed"
UPDATE users SET onboarded_at = now(), set_onboarding_preferences_at = now(), set_onboarding_goals_at = now();
UPDATE families SET timezone = '$(cat /etc/timezone)';
\q
EOF2
systemctl start sureworker.service
systemctl enable sureworker.service
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"suredb\", \"dbuser\":\"sureuser\", \"dbpass\":\"${DBPASS}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/sure.json
chown admin:admin /disk/admin/modules/_config_/sure.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
