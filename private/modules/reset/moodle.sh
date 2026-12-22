#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset moodle##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
# The password policy of Moodle: a digit, a lower case, an upper case and a non-alphanumeric character
PASSWD="$(pwgen -s -c -n 15 1)_"
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/moodle

systemctl stop moodlecron.timer
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS moodledb;
DROP USER IF EXISTS moodleuser;
CREATE USER moodleuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE moodledb OWNER moodleuser ENCODING 'UTF8' TEMPLATE template0;
\q
EOF2

rm -rf $D
mkdir -p $D/moodledata
# The config of the link /usr/local/modules/moodle/config.php. Mails through the local postfix
cat > $D/config.php << EOF2
<?php
unset(\$CFG);
global \$CFG;
\$CFG = new stdClass();
\$CFG->dbtype = "pgsql";
\$CFG->dblibrary = "native";
\$CFG->dbhost = "127.0.0.1";
\$CFG->dbname = "moodledb";
\$CFG->dbuser = "moodleuser";
\$CFG->dbpass = "${DBPASS}";
\$CFG->prefix = "mdl_";
\$CFG->dboptions = ["dbpersist" => 0, "dbport" => 5432];
\$CFG->wwwroot = "https://moodle.${PRIMARY}";
\$CFG->dataroot = "${D}/moodledata";
\$CFG->admin = "admin";
\$CFG->directorypermissions = 02770;
// Apache2 sends what isn't a file to r.php (FallbackResource of the json)
\$CFG->routerconfigured = true;
\$CFG->smtphosts = "127.0.0.1:25";
\$CFG->noreplyaddress = "moodle@${PRIMARY}";
// The release archive is read-only: no plugin installation nor update from the web pages
\$CFG->disableupdateautodeploy = true;
\$CFG->preventexecpath = true;
require_once("/usr/local/modules/moodle/lib/setup.php");
EOF2
chown -R www-data:www-data $D
chmod 640 $D/config.php

cd /usr/local/modules/moodle
sudo -u www-data php -d max_input_vars=5000 admin/cli/install_database.php --agree-license --lang=en --adminuser=admin \
	--adminpass="${PASSWD}" --adminemail="${EMAIL}" --fullname="${CLOUDNAME}" --shortname="${CLOUDNAME}" \
	--summary="Moodle of ${PRIMARY}" > /tmp/reset-moodle-${DATE}.log 2>&1
grep -q "Installation completed successfully" /tmp/reset-moodle-${DATE}.log || echo "moodle: install failed, see /tmp/reset-moodle-${DATE}.log"
# The registration page isn't forced on the admin after the install (registration stays possible from the admin pages)
sudo -u www-data php admin/cli/cfg.php --name=registrationpending --set=0 >> /tmp/reset-moodle-${DATE}.log 2>&1
systemctl enable --now moodlecron.timer

echo "{\"username\":\"admin\", \"password\":\"${PASSWD}\", \"email\":\"${EMAIL}\", \"dbname\":\"moodledb\", \"dbuser\":\"moodleuser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/moodle.json
chown admin:admin /disk/admin/modules/_config_/moodle.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
