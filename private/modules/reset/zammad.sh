#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset zammad##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
AITOKEN="zammad.$(pwgen -s 32 1)"
D=/disk/admin/modules/zammad
M=/usr/local/modules/zammad
PORT=8365

systemctl stop zammadworker.service zammadws.service zammad.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS zammaddb;
DROP USER IF EXISTS zammaduser;
CREATE USER zammaduser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE zammaddb OWNER zammaduser;
\q
EOF2
redis-cli -n 30 flushdb > /dev/null
rm -rf $D
mkdir -p $D/tmp $D/log $D/storage
cat > $D/database.yml << EOF2
production:
  adapter: postgresql
  database: zammaddb
  pool: 50
  timeout: 5000
  encoding: utf8
  username: zammaduser
  password: ${DBPASS}
  host: 127.0.0.1
EOF2
cat > $D/env << EOF2
RAILS_ENV=production
HOME=$D
REDIS_URL=redis://127.0.0.1:6379/30
RAILS_LOG_TO_STDOUT=true
RAILS_SERVE_STATIC_FILES=true
RAILS_TRUSTED_PROXIES=127.0.0.1,::1
ZAMMAD_WEB_CONCURRENCY=0
ZAMMAD_WEBSOCKET_PORT=8366
EOF2
chmod 600 $D/database.yml
chmod 600 $D/env
chown -R admin:admin $D
# The setup of its first page: admin account, address and mails by the postfix of the box
cat > $D/admin.rb << EOF2
UserInfo.current_user_id = 1
Setting.set("fqdn", "zammad.${PRIMARY}")
Setting.set("http_type", "https")
Setting.set("organization", "${CLOUDNAME}")
Setting.set("product_name", "Zammad ${CLOUDNAME}")
Setting.set("user_create_account", false)
request = Struct.new(:remote_ip, :env).new("127.0.0.1", {})
Service::User::AddFirstAdmin.new(user_data: {firstname: "${CLOUDNAME}", lastname: "Admin", email: "${EMAIL}", password: "${PASSWD}"}, request: request).execute
Setting.set("system_init_done", true)
Channel.where(area: "Email::Notification").each do |c|
	smtp = c.options[:outbound][:adapter] == "smtp"
	c.options[:outbound] = {adapter: "smtp", options: {host: "127.0.0.1", port: 25, ssl: false, start_tls: false}} if smtp
	c.active = smtp
	c.save!
end
AI::ProviderConnection.create!(name: "mAxI", provider: "custom_open_ai", config: {url: "http://127.0.0.1:8093/v1", token: "${AITOKEN}", model: "_chat_"}, default_chat: true)
Setting.set("ai_provider", true)
Setting.set("ai_assistance_ticket_summary", true)
Setting.set("ai_assistance_text_tools", true)
EOF2
chown admin:admin $D/admin.rb
su admin -c "cd $M && export PATH=/usr/local/ruby-3.4/bin:\$PATH && set -a && . $D/env && bundle exec rake db:migrate db:seed && bundle exec rails runner $D/admin.rb" > $D/install.log 2>&1 || echo "zammad: admin account failed, see $D/install.log"
rm $D/admin.rb
systemctl reset-failed zammad.service 2> /dev/null
systemctl start zammad.service
systemctl enable zammad.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/ | grep -qE "200" && break
	[ $I -eq 120 ] && echo "zammad: no answer on ${PORT}"
	sleep 1
done
systemctl start zammadws.service zammadworker.service
systemctl enable zammadws.service zammadworker.service
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"zammaddb\", \"dbuser\":\"zammaduser\", \"dbpass\":\"${DBPASS}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/zammad.json
chown admin:admin /disk/admin/modules/_config_/zammad.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
