#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset crater##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/crater
M=/usr/local/modules/crater

systemctl stop cratercron.timer
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt << EOF2
DROP DATABASE IF EXISTS craterDB;
CREATE DATABASE craterDB CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
DROP USER IF EXISTS 'craterUser'@'localhost';
CREATE USER 'craterUser'@'localhost' IDENTIFIED BY '${DBPASS}';
GRANT ALL PRIVILEGES ON craterDB.* TO 'craterUser'@'localhost';
FLUSH PRIVILEGES;
EOF2

rm -rf $D
mkdir -p $D
cp -a $M/storage.bak $D/storage
cp -a $M/bootstrap/cache.bak $D/bootstrapcache
mkdir -p $D/storage/app/public
# SANCTUM_STATEFUL_DOMAINS: the SPA authenticates with the session cookie (host-only: http://<ip>:<port> works too). Mails
# through the local postfix
cat > $D/env << EOF2
APP_ENV=production
APP_KEY=base64:$(head -c 32 /dev/urandom | base64)
APP_DEBUG=false
APP_LOG_LEVEL=warning
APP_URL=https://crater.${PRIMARY}
DB_CONNECTION=mysql
DB_HOST=127.0.0.1
DB_PORT=3306
DB_DATABASE=craterDB
DB_USERNAME=craterUser
DB_PASSWORD=${DBPASS}
BROADCAST_DRIVER=log
CACHE_DRIVER=file
QUEUE_DRIVER=sync
SESSION_DRIVER=file
SESSION_LIFETIME=1440
MAIL_DRIVER=smtp
MAIL_HOST=127.0.0.1
MAIL_PORT=25
MAIL_USERNAME=
MAIL_PASSWORD=
MAIL_ENCRYPTION=
MAIL_FROM_ADDRESS=crater@${PRIMARY}
MAIL_FROM_NAME="${CLOUDNAME}"
SANCTUM_STATEFUL_DOMAINS=crater.${PRIMARY}
TRUSTED_PROXIES="*"
EOF2
chown -R www-data:www-data $D
chmod 640 $D/env

# The installation wizard done here: tables and seed (admin, company), the onboarding marked complete as the DemoSeeder does,
# then our admin, company and preferences
cd $M
sudo -u www-data php artisan migrate --seed --force > /tmp/reset-crater-${DATE}.log 2>&1
sudo -u www-data php artisan db:seed --class=DemoSeeder --force >> /tmp/reset-crater-${DATE}.log 2>&1
printf '%s\n%s\n%s\n' "${EMAIL}" "${PASSWD}" "${CLOUDNAME}" | sudo -u www-data php -d error_reporting=24575 -r '
require "vendor/autoload.php";
$app = require "bootstrap/app.php";
$app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();
$email = trim(fgets(STDIN));
$password = trim(fgets(STDIN));
$name = trim(fgets(STDIN));
$user = Crater\Models\User::whereIs("super admin")->first();
$user->email = $email;
$user->name = "Admin";
$user->password = $password;
$user->save();
$company = $user->companies()->first();
$company->name = $name;
$company->slug = Illuminate\Support\Str::slug($name);
$company->save();
Crater\Models\CompanySetting::setSettings(["currency" => 1, "time_zone" => "UTC", "notification_email" => $email, "carbon_date_format" => "Y-m-d", "moment_date_format" => "YYYY-MM-DD"], $company->id);
echo "Admin " . $user->id . ", company " . $company->id . "\n";
' >> /tmp/reset-crater-${DATE}.log 2>&1
grep -q "^Admin " /tmp/reset-crater-${DATE}.log || echo "crater: install failed, see /tmp/reset-crater-${DATE}.log"
sudo -u www-data php artisan config:cache >> /tmp/reset-crater-${DATE}.log 2>&1
systemctl enable --now cratercron.timer

echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"craterDB\", \"dbuser\":\"craterUser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/crater.json
chown admin:admin /disk/admin/modules/_config_/crater.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
