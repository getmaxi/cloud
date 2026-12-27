#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset koel##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/koel
M=/usr/local/modules/koel

LOG=/tmp/reset-koel-${DATE}.log
systemctl stop koelcron.timer
mysql --defaults-file=/disk/admin/modules/mysql/conf.txt << EOF2
DROP DATABASE IF EXISTS koelDB;
CREATE DATABASE koelDB CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
DROP USER IF EXISTS 'koelUser'@'localhost';
CREATE USER 'koelUser'@'localhost' IDENTIFIED BY '${DBPASS}';
GRANT ALL PRIVILEGES ON koelDB.* TO 'koelUser'@'localhost';
FLUSH PRIVILEGES;
EOF2
rm -rf $D
mkdir -p $D
cp -a $M/storage.bak $D/storage
cp -a $M/bootstrap/cache.bak $D/bootstrapcache
mkdir -p $D/storage/app/public $D/storage/logs $D/storage/framework/cache/data $D/storage/framework/sessions $D/storage/framework/views
mkdir -p $D/music $D/storage/search-indexes
cat > $D/env << EOF2
APP_NAME=Koel
APP_ENV=production
APP_DEBUG=false
APP_URL=https://koel.${PRIMARY}
APP_KEY=base64:$(head -c 32 /dev/urandom | base64)
TRUSTED_PROXIES=127.0.0.1
DB_CONNECTION=mysql
DB_HOST=127.0.0.1
DB_PORT=3306
DB_DATABASE=koelDB
DB_USERNAME=koelUser
DB_PASSWORD=${DBPASS}
STORAGE_DRIVER=local
STREAMING_METHOD=php
SCOUT_DRIVER=tntsearch
CACHE_DRIVER=file
QUEUE_CONNECTION=sync
SESSION_DRIVER=file
BROADCAST_CONNECTION=log
MAIL_MAILER=smtp
MAIL_HOST=smtp.${PRIMARY}
MAIL_PORT=25
MAIL_FROM_ADDRESS=koel@${PRIMARY}
MAIL_FROM_NAME=Koel
EOF2
chmod 640 $D/env
chown -R www-data:www-data $D
cd $M
sudo -u www-data php artisan package:discover > ${LOG} 2>&1
sudo -u www-data php artisan migrate --force >> ${LOG} 2>&1
sudo -u www-data php artisan db:seed --force >> ${LOG} 2>&1
# The first admin is made by koel, with its own email: ours, our password and the folder of the music
printf '%s\n' "${EMAIL}" "${PASSWD}" | sudo -u www-data php -r '
require "vendor/autoload.php";
$app = require "bootstrap/app.php";
$app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();
$user = app(App\Repositories\UserRepository::class)->getOrCreateFirstAdmin();
$user->email = trim(fgets(STDIN));
$user->password = Illuminate\Support\Facades\Hash::make(trim(fgets(STDIN)));
$user->save();
App\Models\Setting::set("media_path", "/disk/admin/modules/koel/music");
echo "Admin " . $user->id . "\n";
' >> ${LOG} 2>&1
grep -q "^Admin " ${LOG} || echo "koel: install failed, see ${LOG}"
systemctl enable --now koelcron.timer
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"koelDB\", \"dbuser\":\"koelUser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/koel.json
chown admin:admin /disk/admin/modules/_config_/koel.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
