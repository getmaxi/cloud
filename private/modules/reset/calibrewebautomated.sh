#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset calibrewebautomated##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/calibrewebautomated
M=/usr/local/modules/calibrewebautomated
PORT=8410
SERVICES="calibrewebautomated calibrewebautomatedingest calibrewebautomatedmetadata"

systemctl stop $SERVICES
rm -rf $D
mkdir -p $D/app $D/library $D/ingest $D/cache $D/metadata_change_logs $D/metadata_temp $D/config/.config/calibre/plugins $D/config/log_archive $D/config/.cwa_conversion_tmp
for I in converted imported failed fixed_originals duplicate_resolutions; do
	mkdir -p $D/config/processed_books/$I
done
cat > $D/env << EOF2
HOME=/config
PATH=$M/venv/bin:/usr/local/bin:/usr/bin:/bin
CALIBRE_DBPATH=/config
CALIBRE_CONFIG_DIR=/config/.config/calibre
CACHE_DIR=$D/cache
CWA_PORT_OVERRIDE=${PORT}
# Its script doesn't find it in dirs.json, and would then watch the library itself
WATCH_FOLDER=/cwa-book-ingest
QT_QPA_PLATFORM=offscreen
EOF2
chmod 600 $D/env
cp $M/CWA_RELEASE $D/app/
echo "{}" > $D/config/client_secrets.json
echo "{}" > $D/config/user_profiles.json
cp $M/empty_library/app.db $D/config/app.db
cp $M/empty_library/metadata.db $D/library/metadata.db
# The account of the empty database is admin / admin123
NAME="${CLOUDNAME}" EMAIL="${EMAIL}" PASSWD="${PASSWD}" FROM="calibrewebautomated@${PRIMARY}" $M/venv/bin/python - $D/config/app.db << 'EOF2' || echo "calibrewebautomated: admin account failed"
import os, sqlite3, sys
from werkzeug.security import generate_password_hash
con = sqlite3.connect(sys.argv[1])
n = con.execute("UPDATE user SET name=?, email=?, password=? WHERE name='admin'", (os.environ["NAME"], os.environ["EMAIL"], generate_password_hash(os.environ["PASSWD"]))).rowcount
con.execute("UPDATE settings SET config_calibre_dir='/calibre-library', config_kepubifypath='/app/calibre-web-automated/bin/kepubify', config_converterpath='/usr/bin/ebook-convert', config_binariesdir='/usr/bin', config_public_reg=0, mail_server='127.0.0.1', mail_port=25, mail_use_ssl=0, mail_login='', mail_from=?", (os.environ["FROM"],))
con.commit()
sys.exit(n != 1)
EOF2
chown -R admin:admin $D
systemctl reset-failed $SERVICES 2> /dev/null
systemctl start $SERVICES
systemctl enable $SERVICES
for I in $(seq 90); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/login | grep -q "200" && break
	[ $I -eq 90 ] && echo "calibrewebautomated: no answer on ${PORT}"
	sleep 1
done
echo "{\"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/calibrewebautomated.json
chown admin:admin /disk/admin/modules/_config_/calibrewebautomated.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
