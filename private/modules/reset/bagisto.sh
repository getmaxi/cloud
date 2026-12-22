#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset bagisto##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/bagisto
M=/usr/local/modules/bagisto

systemctl stop bagistocron.timer
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt << EOF2
DROP DATABASE IF EXISTS bagistoDB;
CREATE DATABASE bagistoDB CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
DROP USER IF EXISTS 'bagistoUser'@'localhost';
CREATE USER 'bagistoUser'@'localhost' IDENTIFIED BY '${DBPASS}';
GRANT ALL PRIVILEGES ON bagistoDB.* TO 'bagistoUser'@'localhost';
FLUSH PRIVILEGES;
EOF2

rm -rf $D
mkdir -p $D
cp -a $M/storage.bak $D/storage
cp -a $M/bootstrap/cache.bak $D/bootstrapcache
mkdir -p $D/storage/app/public
# Mails through the local postfix (SMTP settings of the admin pages, bagisto-dynamic-smtp)
cat > $D/env << EOF2
APP_NAME="${CLOUDNAME}"
APP_ENV=production
APP_KEY=
APP_DEBUG=false
APP_URL=https://bagisto.${PRIMARY}
APP_ADMIN_URL=admin
APP_TIMEZONE=UTC
APP_LOCALE=en
APP_FALLBACK_LOCALE=en
APP_CURRENCY=USD
APP_MAINTENANCE_DRIVER=file
LOG_CHANNEL=stack
LOG_STACK=daily
LOG_DEPRECATIONS_CHANNEL=null
LOG_LEVEL=warning
DB_CONNECTION=mysql
DB_HOST=127.0.0.1
DB_PORT=3306
DB_DATABASE=bagistoDB
DB_USERNAME=bagistoUser
DB_PASSWORD=${DBPASS}
DB_PREFIX=
SESSION_DRIVER=database
SESSION_LIFETIME=120
SESSION_ENCRYPT=false
SESSION_PATH=/
SESSION_DOMAIN=null
BROADCAST_CONNECTION=null
FILESYSTEM_DISK=public
QUEUE_CONNECTION=sync
CACHE_STORE=database
MAIL_MAILER=bagisto-dynamic-smtp
MAIL_SCHEME=null
MAIL_HOST=127.0.0.1
MAIL_PORT=25
MAIL_USERNAME=null
MAIL_PASSWORD=null
MAIL_FROM_ADDRESS=shop@${PRIMARY}
MAIL_FROM_NAME="${CLOUDNAME}"
ADMIN_MAIL_ADDRESS=${EMAIL}
ADMIN_MAIL_NAME=Admin
CONTACT_MAIL_ADDRESS=${EMAIL}
CONTACT_MAIL_NAME="${CLOUDNAME}"
EOF2
chown -R www-data:www-data $D
chmod 640 $D/env

# The unattended installer of Bagisto (key, tables, seed, the default admin), then our admin's email and password
cd $M
sudo -u www-data php artisan bagisto:install --no-interaction --force > /tmp/reset-bagisto-${DATE}.log 2>&1
printf '%s\n%s\n' "${EMAIL}" "${PASSWD}" | sudo -u www-data php -r '
require "vendor/autoload.php";
$app = require "bootstrap/app.php";
$app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();
$email = trim(fgets(STDIN));
$password = trim(fgets(STDIN));
$admin = Webkul\User\Models\Admin::where("email", "admin@example.com")->first();
if (! $admin)
	exit(1);
$admin->email = $email;
$admin->password = Illuminate\Support\Facades\Hash::make($password);
$admin->save();
echo "Admin " . $admin->id . "\n";
' >> /tmp/reset-bagisto-${DATE}.log 2>&1
grep -q "^Admin " /tmp/reset-bagisto-${DATE}.log || echo "bagisto: install failed, see /tmp/reset-bagisto-${DATE}.log"
# The channel of the cloud instead of the demo store
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt bagistoDB << EOF2
UPDATE channel_translations SET name = '${CLOUDNAME}', home_seo = JSON_SET(home_seo, '$.meta_title', '${CLOUDNAME}', '$.meta_keywords', '', '$.meta_description', '');
EOF2
sudo -u www-data php artisan optimize >> /tmp/reset-bagisto-${DATE}.log 2>&1
systemctl enable --now bagistocron.timer

echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"bagistoDB\", \"dbuser\":\"bagistoUser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/bagisto.json
chown admin:admin /disk/admin/modules/_config_/bagisto.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
