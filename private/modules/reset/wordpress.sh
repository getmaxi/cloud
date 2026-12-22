#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset wordpress##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
URL="https://wordpress.${PRIMARY}"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s 14 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/wordpress
M=/usr/local/modules/wordpress

mysql --defaults-file=/disk/admin/modules/mysql/conf.txt << EOF
DROP DATABASE IF EXISTS wordpressDB;
CREATE DATABASE wordpressDB CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
DROP USER IF EXISTS 'wordpressUser'@'localhost';
CREATE USER 'wordpressUser'@'localhost' IDENTIFIED BY '${DBPASS}';
GRANT ALL PRIVILEGES ON wordpressDB.* TO 'wordpressUser'@'localhost';
FLUSH PRIVILEGES;
EOF

# wp-content (themes, plugins, uploads) writable by Apache2: plugins and themes installed or updated from the admin pages.
# WordPress itself is read-only (no core update)
rm -rf $D
mkdir -p $D
cp -a $M/wp-content.bak $D/wp-content
mkdir -p $D/wp-content/uploads $D/wp-content/upgrade
chown -R www-data:www-data $D/wp-content

salt() {
	pwgen -s 64 1
}
cat > $D/wp-config.php << EOF
<?php
define("DB_NAME", "wordpressDB");
define("DB_USER", "wordpressUser");
define("DB_PASSWORD", "${DBPASS}");
define("DB_HOST", "localhost");
define("DB_CHARSET", "utf8mb4");
define("DB_COLLATE", "");
define("AUTH_KEY", "$(salt)");
define("SECURE_AUTH_KEY", "$(salt)");
define("LOGGED_IN_KEY", "$(salt)");
define("NONCE_KEY", "$(salt)");
define("AUTH_SALT", "$(salt)");
define("SECURE_AUTH_SALT", "$(salt)");
define("LOGGED_IN_SALT", "$(salt)");
define("NONCE_SALT", "$(salt)");
\$table_prefix = "wp_";
define("WP_HOME", "${URL}");
define("WP_SITEURL", "${URL}");
define("WP_CONTENT_DIR", "${D}/wp-content");
define("WP_CONTENT_URL", "${URL}/wp-content");
// Plugins and themes installed without FTP (wp-content is www-data's), the read-only WordPress isn't updated
define("FS_METHOD", "direct");
define("WP_AUTO_UPDATE_CORE", false);
// wp-config.php is a link: ABSPATH is the folder of the module, not the one of the link's target
defined("ABSPATH") || define("ABSPATH", "${M}/");
require_once ABSPATH . "wp-settings.php";
EOF
chown root:www-data $D/wp-config.php
chmod 640 $D/wp-config.php

# Installation (wp-admin/install.php) on the command line: tables, site title, admin account, pretty permalinks (Apache2 sends
# what isn't a file to index.php: FallbackResource of the json, no .htaccess)
cat > $D/install.php << 'PHPEOF'
<?php
$_SERVER["HTTP_HOST"] = getenv("WP_HOST");
$_SERVER["HTTPS"] = "on";
$_SERVER["REQUEST_URI"] = "/";
define("WP_INSTALLING", true);
require "/usr/local/modules/wordpress/wp-load.php";
require_once ABSPATH . "wp-admin/includes/upgrade.php";
$result = wp_install(getenv("WP_TITLE"), "admin", getenv("WP_EMAIL"), false, "", wp_slash(getenv("WP_PASSWD")), "en_US");
if (is_wp_error($result)) {
	echo "Error: " . $result->get_error_message() . "\n";
	exit(1);
}
update_option("permalink_structure", "/%postname%/");
flush_rewrite_rules(false);
echo "Installed, user " . $result["user_id"] . "\n";
PHPEOF
WP_HOST="wordpress.${PRIMARY}" WP_TITLE="${CLOUDNAME}" WP_EMAIL="${EMAIL}" WP_PASSWD="${PASSWD}" su www-data -s /bin/sh -c "php $D/install.php" > /tmp/reset-wordpress-${DATE}.log 2>&1
grep -q "^Installed" /tmp/reset-wordpress-${DATE}.log || echo "wordpress: install failed, see /tmp/reset-wordpress-${DATE}.log"
rm -f $D/install.php

echo "{\"username\":\"admin\", \"password\":\"${PASSWD}\", \"email\":\"${EMAIL}\", \"dbname\":\"wordpressDB\", \"dbuser\":\"wordpressUser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/wordpress.json
chown admin:admin /disk/admin/modules/_config_/wordpress.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
