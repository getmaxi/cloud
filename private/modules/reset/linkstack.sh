#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset linkstack##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/linkstack
M=/usr/local/modules/linkstack

LOG=/tmp/reset-linkstack-${DATE}.log
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt << EOF2
DROP DATABASE IF EXISTS linkstackDB;
CREATE DATABASE linkstackDB CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
DROP USER IF EXISTS 'linkstackUser'@'localhost';
CREATE USER 'linkstackUser'@'localhost' IDENTIFIED BY '${DBPASS}';
GRANT ALL PRIVILEGES ON linkstackDB.* TO 'linkstackUser'@'localhost';
FLUSH PRIVILEGES;
EOF2
rm -rf $D
mkdir -p $D
cp -a $M/storage.bak $D/storage
cp -a $M/bootstrap/cache.bak $D/bootstrapcache
mkdir -p $D/storage/app/public $D/storage/logs $D/storage/framework/cache/data $D/storage/framework/sessions $D/storage/framework/views
cp -a $M/assets/img.bak $D/img
cp -a $M/assets/linkstack/images.bak $D/images
cp -a $M/themes.bak $D/themes
cp $M/storage.bak/templates/advanced-config.php $D/advanced-config.php
cat > $D/env << EOF2
LOCALE=en
REGISTER_AUTH=auth
ALLOW_REGISTRATION=false
NOTIFY_EVENTS=false
NOTIFY_UPDATES=false
DISPLAY_FOOTER=true
DISPLAY_CREDIT=true
DISPLAY_CREDIT_FOOTER=true
ADMIN_EMAIL=${EMAIL}
SUPPORTED_DOMAINS=""
HOME_URL=
ALLOW_USER_HTML=true
APP_NAME="LinkStack"
APP_KEY=base64:$(head -c 32 /dev/urandom | base64)
APP_URL=https://linkstack.${PRIMARY}
ENABLE_BUTTON_EDITOR=true
APP_DEBUG=false
APP_ENV=production
LOG_CHANNEL=stack
LOG_LEVEL=warning
MAINTENANCE_MODE=false
DB_CONNECTION=mysql
DB_HOST=127.0.0.1
DB_PORT=3306
DB_DATABASE=linkstackDB
DB_USERNAME=linkstackUser
DB_PASSWORD=${DBPASS}
MAIL_MAILER=smtp
MAIL_HOST=smtp.${PRIMARY}
MAIL_PORT=25
MAIL_USERNAME=
MAIL_PASSWORD=
MAIL_ENCRYPTION=
MAIL_FROM_ADDRESS=linkstack@${PRIMARY}
MAIL_FROM_NAME="LinkStack"
BROADCAST_DRIVER=log
CACHE_DRIVER=file
QUEUE_CONNECTION=sync
SESSION_DRIVER=file
SESSION_LIFETIME=1440
FORCE_HTTPS=false
FORCE_ROUTE_HTTPS=false
ENABLE_THEME_UPDATER=false
EOF2
chmod 640 $D/env
chown -R www-data:www-data $D
# The installer done here: tables, pages, buttons, then the admin
cd $M
sudo -u www-data php artisan migrate --force > ${LOG} 2>&1
sudo -u www-data php artisan db:seed --force >> ${LOG} 2>&1
sudo -u www-data php artisan db:seed --class=PageSeeder --force >> ${LOG} 2>&1
sudo -u www-data php artisan db:seed --class=ButtonSeeder --force >> ${LOG} 2>&1
printf '%s\n' "${EMAIL}" "${PASSWD}" "${CLOUDNAME}" | sudo -u www-data php -r '
require "vendor/autoload.php";
$app = require "bootstrap/app.php";
$app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();
$email = trim(fgets(STDIN));
$password = trim(fgets(STDIN));
$name = trim(fgets(STDIN));
App\Models\User::query()->delete();
$user = App\Models\User::create(["name" => $name, "email" => $email, "email_verified_at" => now(), "password" => Illuminate\Support\Facades\Hash::make($password), "littlelink_name" => $name, "littlelink_description" => "", "block" => "no"]);
App\Models\User::where("id", $user->id)->update(["role" => "admin", "email_verified_at" => now()]);
echo "Admin " . $user->id . "\n";
' >> ${LOG} 2>&1
grep -q "^Admin " ${LOG} || echo "linkstack: install failed, see ${LOG}"
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"linkstackDB\", \"dbuser\":\"linkstackUser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/linkstack.json
chown admin:admin /disk/admin/modules/_config_/linkstack.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
