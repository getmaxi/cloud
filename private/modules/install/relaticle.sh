#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

B=/home/ai/build/$MODULE
FILE=relaticle-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/relaticle/relaticle/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
COMPOSER_ALLOW_SUPERUSER=1 composer install --no-dev --optimize-autoloader --no-interaction --ignore-platform-reqs --no-scripts || exit 1
CI=true pnpm install --frozen-lockfile || exit 1
NODE_OPTIONS=--max-old-space-size=4096 pnpm run build || exit 1
rm -rf node_modules
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
cd $DIR
# .env, storage and bootstrap/cache are writable on /disk, seeded by the reset
mv storage storage.bak
mv bootstrap/cache bootstrap/cache.bak
ln -sf /disk/admin/modules/relaticle/storage storage
ln -sfn /disk/admin/modules/relaticle/storage/app/public public/storage
# Written for PHP 8.5: the same in 8.4 for its clone with changes and the property of its trait
sed -i "s/return clone (\$this, \[\(.*\)\]);/return new self(...array_merge(get_object_vars(\$this), [\1]));/" packages/Documentation/src/Support/DocPage.php packages/Documentation/src/Support/DocCategory.php
sed -i "s/protected static ?string \$badgeColor = 'gray';/public static function getBadgeColor(Model \$ownerRecord, string \$pageClass): ?string\n    {\n        return 'gray';\n    }/" app/Filament/Concerns/CountsRelatedRecords.php
# Its login asks the email first and registers an unknown one, not possible for the autologin: this page (homepage) signs in the first
# user when mod_app has set Remote-User (the admin only)
cat >> routes/web.php << 'EOF2'

Route::get('/_rllogin', function () {
	if (request()->server('HTTP_REMOTE_USER') && ! auth('web')->check()) {
		auth('web')->login(App\Models\User::query()->oldest()->firstOrFail());
		session()->regenerate();
	}
	return redirect('/app');
});
EOF2
php -l routes/web.php || exit 1
for I in packages/Documentation/src/Support/DocPage.php packages/Documentation/src/Support/DocCategory.php app/Filament/Concerns/CountsRelatedRecords.php; do
	php -l $I || exit 1
done
ln -sf /disk/admin/modules/relaticle/bootstrapcache bootstrap/cache
ln -sf /disk/admin/modules/relaticle/env .env
# Its self hosted models by the chat completions: aiRouting has no Responses API
sed -i "/'selfhosted' => \[/,/\]/s/'driver' => 'openai'/'driver' => 'openai-compatible'/" config/ai.php
grep -q "'driver' => 'openai-compatible'" config/ai.php || exit 1
[ -d $DIR/public/build ] || exit 1
