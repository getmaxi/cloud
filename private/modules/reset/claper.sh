#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset claper##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/claper
M=/usr/local/modules/claper
PORT=8362

systemctl stop claper.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS claperdb;
DROP USER IF EXISTS claperuser;
CREATE USER claperuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE claperdb OWNER claperuser;
\q
EOF2
rm -rf $D
mkdir -p $D/uploads
cat > $D/env << EOF2
HOME=$D
RELEASE_TMP=$D
RELEASE_DISTRIBUTION=none
LISTEN_IP=127.0.0.1
PORT=${PORT}
BASE_URL=https://claper.${PRIMARY}
DATABASE_URL=postgresql://claperuser:${DBPASS}@127.0.0.1:5432/claperdb
SECRET_KEY_BASE=$(pwgen -s 64 1)
SAME_SITE_COOKIE=Lax
SECURE_COOKIE=false
PRESENTATION_STORAGE=local
PRESENTATION_STORAGE_DIR=$D/uploads
MAX_FILE_SIZE_MB=100
ENABLE_ACCOUNT_CREATION=false
MAIL_TRANSPORT=smtp
MAIL_FROM=claper@${PRIMARY}
MAIL_FROM_NAME=Claper
SMTP_RELAY=127.0.0.1
SMTP_PORT=25
SMTP_AUTH=never
SMTP_TLS=never
SMTP_SSL=false
EOF2
# Tables, roles and the admin account
cat > $D/admin.exs << EOF2
Claper.Release.migrate()
Claper.Release.seeds()
{:ok, _, _} = Ecto.Migrator.with_repo(Claper.Repo, fn _ ->
	# The seeds make admin@claper.co with a known password
	user = Claper.Accounts.get_user_by_email("admin@claper.co")
	{:ok, user} = Claper.Accounts.update_user(user, %{email: "${EMAIL}", first_name: "${CLOUDNAME}", last_name: "Admin"})
	{:ok, _} = Claper.Accounts.reset_user_password(user, %{password: "${PASSWD}", password_confirmation: "${PASSWD}"})
end)
EOF2
chmod 600 $D/env
chown -R admin:admin $D
su admin -c "cd $D && set -a && . $D/env && $M/bin/claper eval 'Code.eval_file(\"$D/admin.exs\")'" > $D/install.log 2>&1 || echo "claper: admin account failed, see $D/install.log"
rm $D/admin.exs
systemctl reset-failed claper.service 2> /dev/null
systemctl start claper.service
systemctl enable claper.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/users/log_in | grep -qE "200" && break
	[ $I -eq 60 ] && echo "claper: no answer on ${PORT}"
	sleep 1
done
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"claperdb\", \"dbuser\":\"claperuser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/claper.json
chown admin:admin /disk/admin/modules/_config_/claper.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
