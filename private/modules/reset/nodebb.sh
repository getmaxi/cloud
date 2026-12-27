#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset nodebb##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/nodebb
M=/usr/local/modules/nodebb
PORT=8339

systemctl stop nodebb.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS nodebbdb;
DROP USER IF EXISTS nodebbuser;
CREATE USER nodebbuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE nodebbdb OWNER nodebbuser;
\q
EOF2
rm -rf $D
mkdir -p $D/uploads $D/build $D/logs
cat > $D/setup.json << EOF2
{
	"url": "https://nodebb.${PRIMARY}",
	"secret": "$(pwgen -s 40 1)",
	"database": "postgres",
	"postgres:host": "127.0.0.1",
	"postgres:port": "5432",
	"postgres:username": "nodebbuser",
	"postgres:password": "${DBPASS}",
	"postgres:database": "nodebbdb",
	"port": "${PORT}",
	"bind_address": "127.0.0.1",
	"admin:username": "${CLOUDNAME}",
	"admin:password": "${PASSWD}",
	"admin:password:confirm": "${PASSWD}",
	"admin:email": "${EMAIL}"
}
EOF2
cp -a $M/uploads.bak/. $D/uploads/
# The links of build/ are relative
ln -s $M/node_modules $D/node_modules
chmod 600 $D/setup.json
chown -R admin:admin $D
# The setup also builds the styles and the scripts (build/ is a link to /disk)
su admin -c "cd $M && HOME=$D ./nodebb setup \"\$(cat $D/setup.json)\"" > $D/install.log 2>&1 || echo "nodebb: setup failed, see $D/install.log"
rm -f $D/setup.json
jq --tab '. + {bind_address:"127.0.0.1", trust_proxy:true, upload_path:"'$D'/uploads"}' $D/config.json > $D/config.new && cat $D/config.new > $D/config.json
rm -f $D/config.new
chmod 600 $D/config.json
systemctl reset-failed nodebb.service 2> /dev/null
systemctl start nodebb.service
systemctl enable nodebb.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/api/config | grep -qE "200" && break
	[ $I -eq 60 ] && echo "nodebb: no answer on ${PORT}"
	sleep 1
done
echo "{\"email\":\"${EMAIL}\", \"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\", \"dbname\":\"nodebbdb\", \"dbuser\":\"nodebbuser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/nodebb.json
chown admin:admin /disk/admin/modules/_config_/nodebb.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
