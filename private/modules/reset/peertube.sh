#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset peertube##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/peertube
M=/usr/local/modules/peertube
PORT=8346

systemctl stop peertube.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS peertubedb;
DROP USER IF EXISTS peertubeuser;
CREATE USER peertubeuser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE peertubedb OWNER peertubeuser;
\q
EOF2
su postgres -c "psql -q -d peertubedb" << EOF2
CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE EXTENSION IF NOT EXISTS unaccent;
EOF2
rm -rf $D
mkdir -p $D/config $D/storage
cp $M/config/default.yaml $D/config/
cat > $D/config/production.yaml << EOF2
listen:
  hostname: '127.0.0.1'
  port: ${PORT}
webserver:
  https: true
  hostname: 'peertube.${PRIMARY}'
  port: 443
secrets:
  peertube: '$(openssl rand -hex 32)'
trust_proxy:
  - 'loopback'
database:
  hostname: '127.0.0.1'
  port: 5432
  name: 'peertubedb'
  username: 'peertubeuser'
  password: '${DBPASS}'
redis:
  hostname: '127.0.0.1'
  port: 6379
  db: 23
smtp:
  hostname: '127.0.0.1'
  port: 25
  tls: false
  disable_starttls: true
  from_address: 'peertube@${PRIMARY}'
storage:
EOF2
for F in tmp tmp_persistent bin avatars web_videos streaming_playlists original_video_files redundancy logs previews thumbnails storyboards torrents captions cache plugins well_known uploads client_overrides; do
	mkdir -p $D/storage/$F
	echo "  $F: '$D/storage/$F/'" >> $D/config/production.yaml
done
cat >> $D/config/production.yaml << EOF2
signup:
  enabled: false
admin:
  email: '${EMAIL}'
instance:
  name: 'PeerTube'
EOF2
chmod 600 $D/config/production.yaml
chown -R admin:admin $D
redis-cli -n 23 flushdb > /dev/null
# The first start creates the account root with this password, renamed below
echo "PT_INITIAL_ROOT_PASSWORD=${PASSWD}" > $D/env
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed peertube.service 2> /dev/null
systemctl start peertube.service
systemctl enable peertube.service
for I in $(seq 90); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/api/v1/config | grep -qE "200" && break
	[ $I -eq 90 ] && echo "peertube: no answer on ${PORT}"
	sleep 1
done
# Its welcome screens, seen
su postgres -c "psql -q -d peertubedb" << EOF2 || echo "peertube: welcome screens failed"
UPDATE "user" SET "noWelcomeModal" = true, "noInstanceConfigWarningModal" = true, "noAccountSetupWarningModal" = true;
\q
EOF2
echo "NODE_ENV=production" > $D/env
echo "{\"email\":\"${EMAIL}\", \"username\":\"root\", \"password\":\"${PASSWD}\", \"dbname\":\"peertubedb\", \"dbuser\":\"peertubeuser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/peertube.json
chown admin:admin /disk/admin/modules/_config_/peertube.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
