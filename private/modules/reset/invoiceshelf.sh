#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset invoiceshelf##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/invoiceshelf
M=/usr/local/modules/invoiceshelf

LOG=/tmp/reset-invoiceshelf-${DATE}.log
systemctl stop invoiceshelfcron.timer
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt << EOF2
DROP DATABASE IF EXISTS invoiceshelfDB;
CREATE DATABASE invoiceshelfDB CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
DROP USER IF EXISTS 'invoiceshelfUser'@'localhost';
CREATE USER 'invoiceshelfUser'@'localhost' IDENTIFIED BY '${DBPASS}';
GRANT ALL PRIVILEGES ON invoiceshelfDB.* TO 'invoiceshelfUser'@'localhost';
FLUSH PRIVILEGES;
EOF2
rm -rf $D
mkdir -p $D
cp -a $M/storage.bak $D/storage
cp -a $M/bootstrap/cache.bak $D/bootstrapcache
mkdir -p $D/storage/app/public $D/storage/logs $D/storage/framework/cache/data $D/storage/framework/sessions $D/storage/framework/views
cat > $D/env << EOF2
APP_ENV=production
APP_DEBUG=false
APP_KEY=base64:$(head -c 32 /dev/urandom | base64)
APP_NAME="InvoiceShelf"
APP_TIMEZONE=UTC
APP_URL=https://invoiceshelf.${PRIMARY}
APP_LOCALE=en
DB_CONNECTION=mysql
DB_HOST=127.0.0.1
DB_PORT=3306
DB_DATABASE=invoiceshelfDB
DB_USERNAME=invoiceshelfUser
DB_PASSWORD=${DBPASS}
SESSION_DOMAIN=null
SESSION_LIFETIME=1440
SANCTUM_STATEFUL_DOMAINS=invoiceshelf.${PRIMARY}
TRUSTED_PROXIES="*"
MAIL_MAILER=smtp
MAIL_HOST=smtp.${PRIMARY}
MAIL_PORT=25
MAIL_FROM_ADDRESS=invoiceshelf@${PRIMARY}
MAIL_FROM_NAME="${CLOUDNAME}"
EOF2
chmod 640 $D/env
chown -R www-data:www-data $D
cd $M
# The installation wizard done here: tables and seed (admin, company), then our admin, company and preferences
sudo -u www-data php artisan package:discover > ${LOG} 2>&1
sudo -u www-data php artisan migrate --seed --force >> ${LOG} 2>&1
printf '%s\n' "${EMAIL}" "${PASSWD}" "${CLOUDNAME}" | sudo -u www-data php -r '
require "vendor/autoload.php";
$app = require "bootstrap/app.php";
$app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();
$email = trim(fgets(STDIN));
$password = trim(fgets(STDIN));
$name = trim(fgets(STDIN));
$user = App\Models\User::whereIs("super admin")->first();
$user->email = $email;
$user->name = "Admin";
$user->password = $password;
$user->save();
$company = $user->companies()->first();
$company->name = $name;
$company->slug = Illuminate\Support\Str::slug($name);
$company->save();
$user->setSettings(["language" => "en"]);
$currency = App\Models\Currency::where("code", "USD")->value("id");
App\Models\CompanySetting::setSettings(["currency" => $currency, "time_zone" => "UTC", "language" => "en", "fiscal_year" => "1-12", "notification_email" => $email, "carbon_date_format" => "Y-m-d", "moment_date_format" => "YYYY-MM-DD"], $company->id);
App\Models\Setting::setSetting("profile_complete", "COMPLETED");
if (method_exists(App\Space\InstallUtils::class, "createDbMarker"))
	App\Space\InstallUtils::createDbMarker();
echo "Admin " . $user->id . ", company " . $company->id . "\n";
' >> ${LOG} 2>&1
grep -q "^Admin " ${LOG} || echo "invoiceshelf: install failed, see ${LOG}"
systemctl enable --now invoiceshelfcron.timer
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"invoiceshelfDB\", \"dbuser\":\"invoiceshelfUser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/invoiceshelf.json
chown admin:admin /disk/admin/modules/_config_/invoiceshelf.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
