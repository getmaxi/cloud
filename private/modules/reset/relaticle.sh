#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset relaticle##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
AITOKEN="relaticle.$(pwgen -s 32 1)"
D=/disk/admin/modules/relaticle
M=/usr/local/modules/relaticle
SERVICES="relaticlehorizon relaticlereverb relaticlescheduler"

systemctl stop $SERVICES
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS relaticledb;
DROP USER IF EXISTS relaticleuser;
CREATE USER relaticleuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE relaticledb OWNER relaticleuser;
\q
EOF2
rm -rf $D
mkdir -p $D
cp -a $M/storage.bak $D/storage
cp -a $M/bootstrap/cache.bak $D/bootstrapcache
mkdir -p $D/storage/app/public $D/storage/framework/cache $D/storage/framework/sessions $D/storage/framework/views $D/storage/logs
redis-cli -n 40 flushdb > /dev/null
redis-cli -n 41 flushdb > /dev/null
# Its content security policy would block the script of the automatic login
cat > $D/env << EOF2
APP_NAME=Relaticle
APP_ENV=production
APP_KEY=base64:$(openssl rand -base64 32)
APP_DEBUG=false
APP_TIMEZONE=UTC
APP_URL=https://relaticle.${PRIMARY}
TRUSTED_PROXIES=127.0.0.1
REQUIRE_EMAIL_VERIFICATION=false
CSP_MODE=off
CONTACT_EMAIL=${EMAIL}
LOG_CHANNEL=single
LOG_LEVEL=warning
DB_CONNECTION=pgsql
DB_HOST=127.0.0.1
DB_PORT=5432
DB_DATABASE=relaticledb
DB_USERNAME=relaticleuser
DB_PASSWORD=${DBPASS}
SESSION_DRIVER=database
QUEUE_CONNECTION=redis
CACHE_STORE=redis
CACHE_PREFIX=relaticle_cache
FILESYSTEM_DISK=local
MEDIA_DISK=local
REDIS_CLIENT=phpredis
REDIS_HOST=127.0.0.1
REDIS_PORT=6379
REDIS_DB=40
REDIS_CACHE_DB=41
MAIL_MAILER=smtp
MAIL_HOST=smtp.${PRIMARY}
MAIL_PORT=25
MAIL_ENCRYPTION=null
MAIL_FROM_ADDRESS=relaticle@${PRIMARY}
MAIL_FROM_NAME=Relaticle
BROADCAST_CONNECTION=reverb
REVERB_APP_ID=relaticle
REVERB_APP_KEY=$(pwgen -s 20 1)
REVERB_APP_SECRET=$(pwgen -s 32 1)
REVERB_HOST=relaticle.${PRIMARY}
REVERB_PORT=443
REVERB_SCHEME=https
BROADCAST_REVERB_HOST=127.0.0.1
BROADCAST_REVERB_PORT=8402
BROADCAST_REVERB_SCHEME=http
PASSKEYS_USER_HANDLE_SECRET=$(pwgen -s 40 1)
RELATICLE_UPDATE_CHECK=false
RELATICLE_FEATURE_SOCIAL_AUTH=false
HORIZON_DEFAULT_MAX=2
HORIZON_IMPORTS_MAX=1
HORIZON_ENRICHMENT_MAX=1
HORIZON_EMAILS_PRIORITY_MAX=1
HORIZON_EMAILS_BULK_MAX=1
HORIZON_EMAILS_SYNC_MAX=1
HORIZON_EMAILS_IMPORT_MAX=1
HORIZON_CHAT_MAX=2
SELF_HOSTED_AI_URL=http://127.0.0.1:8093/v1
SELF_HOSTED_AI_KEY=${AITOKEN}
SELF_HOSTED_AI_MODELS=_chat_
EOF2
chown -R www-data:admin $D
chmod 640 $D/env
cd $M || exit 1
sudo -u www-data php artisan migrate --force > $D/migrate.log 2>&1 || echo "relaticle: migration failed, see $D/migrate.log"
sudo -u www-data php artisan passport:keys --force > /dev/null 2>&1
chmod 640 $D/env
# The user and its workspace, without the pages of the first login
sudo -u www-data php artisan make:filament-user --panel=app --name="${CLOUDNAME}" --email="${EMAIL}" --password="${PASSWD}" > $D/user.log 2>&1 || echo "relaticle: admin account failed, see $D/user.log"
cat > $D/workspace.php << 'EOF2'
$user = App\Models\User::query()->firstOrFail();
Illuminate\Support\Facades\Auth::login($user);
$workspace = app(App\Actions\Jetstream\CreateWorkspace::class)->create($user, ["name" => $user->name]);
$workspace->forceFill(["onboarding_step" => null])->save();
echo "workspace ok";
EOF2
sudo -u www-data env HOME=$D/storage php artisan tinker --execute="$(cat $D/workspace.php)" 2>&1 | grep -q "workspace ok" || echo "relaticle: workspace failed"
sudo -u www-data php artisan sysadmin:create --no-interaction --name="${CLOUDNAME}" --email="${EMAIL}" --password="${PASSWD}" > /dev/null 2>&1 || echo "relaticle: system administrator failed"
rm -f $D/workspace.php
systemctl reset-failed $SERVICES 2> /dev/null
systemctl start $SERVICES
systemctl enable $SERVICES
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"relaticledb\", \"dbuser\":\"relaticleuser\", \"dbpass\":\"${DBPASS}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/relaticle.json
chown admin:admin /disk/admin/modules/_config_/relaticle.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
