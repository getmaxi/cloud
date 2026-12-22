#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset woocommerce##################"
DATE=$(date +%s)
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
URL="https://woocommerce.${PRIMARY}"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/woocommerce
M=/usr/local/modules/woocommerce

mysql --defaults-file=/disk/admin/modules/mysql/conf.txt << EOF2
DROP DATABASE IF EXISTS woocommerceDB;
CREATE DATABASE woocommerceDB CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
DROP USER IF EXISTS 'woocommerceUser'@'localhost';
CREATE USER 'woocommerceUser'@'localhost' IDENTIFIED BY '${DBPASS}';
GRANT ALL PRIVILEGES ON woocommerceDB.* TO 'woocommerceUser'@'localhost';
FLUSH PRIVILEGES;
EOF2

# wp-content (themes, plugins with WooCommerce, uploads) writable by Apache2: plugins and themes installed or updated from the
# admin pages. WordPress itself is read-only (no core update)
rm -rf $D
mkdir -p $D
cp -a $M/wp-content.bak $D/wp-content
cp -a $M/plugin/woocommerce $D/wp-content/plugins/
mkdir -p $D/wp-content/uploads $D/wp-content/upgrade
chown -R www-data:www-data $D/wp-content

salt() {
	pwgen -s 64 1
}
cat > $D/wp-config.php << EOF2
<?php
define("DB_NAME", "woocommerceDB");
define("DB_USER", "woocommerceUser");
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
EOF2
chown root:www-data $D/wp-config.php
chmod 640 $D/wp-config.php

# Installation (wp-admin/install.php) on the command line, then WooCommerce activated with its tables and pages
cat > $D/install.php << 'PHPEOF'
<?php
$_SERVER["HTTP_HOST"] = getenv("WP_HOST");
$_SERVER["HTTPS"] = "on";
$_SERVER["REQUEST_URI"] = "/";
define("WP_INSTALLING", true);
require "/usr/local/modules/woocommerce/wp-load.php";
require_once ABSPATH . "wp-admin/includes/upgrade.php";
require_once ABSPATH . "wp-admin/includes/plugin.php";
$result = wp_install(getenv("WP_TITLE"), "admin", getenv("WP_EMAIL"), false, "", wp_slash(getenv("WP_PASSWD")), "en_US");
if (is_wp_error($result)) {
	echo "Error: " . $result->get_error_message() . "\n";
	exit(1);
}
echo "Installed, user " . $result["user_id"] . "\n";
wp_set_current_user($result["user_id"]);
$activated = activate_plugin("woocommerce/woocommerce.php");
if (is_wp_error($activated)) {
	echo "Error: " . $activated->get_error_message() . "\n";
	exit(1);
}
echo "WooCommerce activated\n";
PHPEOF
cat > $D/install2.php << 'PHPEOF'
<?php
$_SERVER["HTTP_HOST"] = getenv("WP_HOST");
$_SERVER["HTTPS"] = "on";
$_SERVER["REQUEST_URI"] = "/";
require "/usr/local/modules/woocommerce/wp-load.php";
// Tables, roles and pages (shop, cart, checkout, my account), as the first admin request after the activation would do
WC_Install::install();
// Pretty permalinks (/shop/, /product/...): Apache2 sends what isn't a file to index.php (FallbackResource of the json, no .htaccess)
update_option("permalink_structure", "/%postname%/");
flush_rewrite_rules(false);
update_option("woocommerce_store_address", "");
update_option("woocommerce_email_from_address", getenv("WP_EMAIL"));
echo "WooCommerce installed " . get_option("woocommerce_version") . ", shop page " . wc_get_page_id("shop") . "\n";
PHPEOF
export WP_HOST="woocommerce.${PRIMARY}" WP_TITLE="${CLOUDNAME}" WP_EMAIL="${EMAIL}" WP_PASSWD="${PASSWD}"
su www-data -s /bin/sh -c "php $D/install.php && php $D/install2.php" > /tmp/reset-woocommerce-${DATE}.log 2>&1
grep -q "^WooCommerce installed" /tmp/reset-woocommerce-${DATE}.log || echo "woocommerce: install failed, see /tmp/reset-woocommerce-${DATE}.log"
rm -f $D/install.php $D/install2.php

echo "{\"username\":\"admin\", \"password\":\"${PASSWD}\", \"email\":\"${EMAIL}\", \"dbname\":\"woocommerceDB\", \"dbuser\":\"woocommerceUser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/woocommerce.json
chown admin:admin /disk/admin/modules/_config_/woocommerce.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
