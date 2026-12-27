#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset dolibarr##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
AITOKEN="dolibarr.$(pwgen -s 32 1)"
D=/disk/admin/modules/dolibarr
M=/usr/local/modules/dolibarr

LOG=/tmp/reset-dolibarr-${DATE}.log
systemctl stop dolibarrcron.timer
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt << EOF2
DROP DATABASE IF EXISTS dolibarrDB;
CREATE DATABASE dolibarrDB CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
DROP USER IF EXISTS 'dolibarrUser'@'localhost';
CREATE USER 'dolibarrUser'@'localhost' IDENTIFIED BY '${DBPASS}';
GRANT ALL PRIVILEGES ON dolibarrDB.* TO 'dolibarrUser'@'localhost';
FLUSH PRIVILEGES;
EOF2
rm -rf $D
mkdir -p $D/documents $D/custom
cat > $D/conf.php << EOF2
<?php
\$dolibarr_main_url_root='https://dolibarr.${PRIMARY}';
\$dolibarr_main_document_root='$M/htdocs';
\$dolibarr_main_url_root_alt='/custom';
\$dolibarr_main_document_root_alt='$M/htdocs/custom';
\$dolibarr_main_data_root='$D/documents';
\$dolibarr_main_db_host='localhost';
\$dolibarr_main_db_port='3306';
\$dolibarr_main_db_name='dolibarrDB';
\$dolibarr_main_db_prefix='llx_';
\$dolibarr_main_db_user='dolibarrUser';
\$dolibarr_main_db_pass='${DBPASS}';
\$dolibarr_main_db_type='mysqli';
\$dolibarr_main_db_character_set='utf8mb4';
\$dolibarr_main_db_collation='utf8mb4_unicode_ci';
\$dolibarr_main_authentication='dolibarr';
\$dolibarr_main_prod='1';
\$dolibarr_main_force_https='0';
\$dolibarr_nocsrfcheck='0';
\$dolibarr_main_instance_unique_id='$(openssl rand -hex 16)';
\$dolibarr_mailing_limit_sendbyweb='0';
\$dolibarr_ai_allow_local_endpoints='1';
EOF2
CRONKEY=$(pwgen -s 24 1)
echo "CRONKEY=${CRONKEY}" > $D/env
chmod 640 $D/env
chown -R www-data:www-data $D
chmod 640 $D/conf.php

# The installation wizard done here, as the docker image of the project does: tables, keys, functions, data
cd $M/htdocs/install/mysql
MY="mysql --defaults-file=/disk/admin/modules/mysql/conf.txt dolibarrDB"
for F in $(ls tables/*.sql | grep -v "\.key\.sql$") $(ls tables/*.key.sql) functions/functions.sql $(ls data/*.sql); do
	sed -e "s/--.*//" -e "s/__ENTITY__/1/g" $F | $MY >> ${LOG} 2>&1 || echo "$F" >> ${LOG}
done
# Admin, version, company name, then the lock against the wizard
HASH=$(printf "%s" "${PASSWD}" | php -r 'echo password_hash(stream_get_contents(STDIN), PASSWORD_DEFAULT);')
VERSION=$(cat $M/htdocs/filefunc.inc.php $M/htdocs/version.inc.php 2> /dev/null | sed -n "s/^define('DOL_VERSION', *'\(.*\)').*/\1/p" | head -1)
$MY >> ${LOG} 2>&1 << EOF2 || echo "dolibarr: install failed, see ${LOG}"
INSERT INTO llx_user (entity, login, pass_crypted, lastname, email, admin, statut, datec) VALUES (0, '${CLOUDNAME}', '${HASH}', 'Admin', '${EMAIL}', 1, 1, NOW());
DELETE FROM llx_const WHERE name IN ('MAIN_VERSION_LAST_INSTALL', 'MAIN_NOT_INSTALLED', 'MAIN_LANG_DEFAULT', 'MAIN_INFO_SOCIETE_NOM', 'MAIN_INFO_SOCIETE_COUNTRY', 'DATABASE_PWD_ENCRYPTED', 'MAIN_SECURITY_HASH_ALGO', 'MAIN_MAIL_SENDMODE', 'MAIN_MAIL_SMTP_SERVER', 'MAIN_MAIL_SMTP_PORT', 'MAIN_MAIL_EMAIL_FROM', 'CRON_KEY');
INSERT INTO llx_const (name, value, type, visible, entity) VALUES
	('MAIN_VERSION_LAST_INSTALL', '${VERSION}', 'chaine', 0, 0),
	('DATABASE_PWD_ENCRYPTED', '1', 'chaine', 0, 0),
	('MAIN_SECURITY_HASH_ALGO', 'password_hash', 'chaine', 0, 0),
	('MAIN_LANG_DEFAULT', 'auto', 'chaine', 0, 1),
	('MAIN_INFO_SOCIETE_NOM', '${CLOUDNAME}', 'chaine', 0, 1),
	('MAIN_INFO_SOCIETE_COUNTRY', '11:US:United States', 'chaine', 0, 1),
	('MAIN_MAIL_SENDMODE', 'smtps', 'chaine', 0, 0),
	('MAIN_MAIL_SMTP_SERVER', '127.0.0.1', 'chaine', 0, 0),
	('MAIN_MAIL_SMTP_PORT', '25', 'chaine', 0, 0),
	('MAIN_MAIL_EMAIL_FROM', 'dolibarr@${PRIMARY}', 'chaine', 0, 1),
	('CRON_KEY', '${CRONKEY}', 'chaine', 0, 0),
	('AI_API_SERVICE', 'custom', 'chaine', 0, 1),
	('AI_API_CUSTOM_URL', 'http://127.0.0.1:8093/v1/', 'chaine', 0, 1),
	('AI_API_CUSTOM_KEY', '${AITOKEN}', 'chaine', 0, 1),
	('AI_API_CUSTOM_MODEL_TEXT', '_chat_', 'chaine', 0, 1);
EOF2
# The base modules: users, companies, products, invoices, banks, scheduled jobs, AI
printf '%s\n' "${CLOUDNAME}" | sudo -u www-data php -r '
chdir("/usr/local/modules/dolibarr/htdocs");
define("NOSESSION", 1);
define("NOLOGIN", 1);
define("NOCSRFCHECK", 1);
require "master.inc.php";
require DOL_DOCUMENT_ROOT . "/core/lib/admin.lib.php";
$user->fetch(0, trim(fgets(STDIN)));
foreach (["modUser", "modSociete", "modProduct", "modFacture", "modBanque", "modCron", "modAi"] as $module)
	activateModule($module);
echo "Modules " . count($conf->modules) . "\n";
' >> ${LOG} 2>&1
grep -q "^Modules " ${LOG} || echo "dolibarr: modules failed, see ${LOG}"
echo 440 > $D/documents/install.lock
chown www-data:www-data $D/documents/install.lock
systemctl enable --now dolibarrcron.timer
echo "{\"email\":\"${EMAIL}\", \"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\", \"dbname\":\"dolibarrDB\", \"dbuser\":\"dolibarrUser\", \"dbpass\":\"${DBPASS}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/dolibarr.json
chown admin:admin /disk/admin/modules/_config_/dolibarr.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
