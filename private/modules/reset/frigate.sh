#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset frigate##################"
D=/disk/admin/modules/frigate
M=/usr/local/modules/frigate
PORT=8395
SERVICES="frigatego2rtc frigate frigatenginx"

systemctl stop $SERVICES
rm -rf $D
mkdir -p $D/config $D/media $D/nginx/logs
# The port has no login: only Apache reaches it, for the administrators of the box. The cameras are added from the web app
cat > $D/config/config.yml << EOF2
mqtt:
  enabled: false
auth:
  enabled: false
tls:
  enabled: false
networking:
  listen:
    internal: 127.0.0.1:${PORT}
    external: 127.0.0.1:8396
detectors:
  cpu1:
    type: cpu
    num_threads: 2
cameras: {}
EOF2
cat > $D/env << EOF2
HOME=$D
PYTHONPATH=/opt/frigate
CONFIG_FILE=/config/config.yml
LIBAVFORMAT_VERSION_MAJOR=61
S6_LOGGING_SCRIPT=
EOF2
# Its migrations are searched in the working directory
ln -s $M/migrations $D/migrations
# nginx (recordings, live video) with the settings of the docker image
cp -a $M/nginx/conf $D/nginx/conf
cp -a $M/rootfs.docker/usr/local/nginx/conf/* $D/nginx/conf/
sed -i -e "s|^user root;||" -e "s|^worker_processes auto;|worker_processes 1;|" -e "s|/var/run/nginx.pid|/run/frigate/nginx.pid|" -e "s|error_log /dev/stdout|error_log stderr|" -e "s|access_log /dev/stdout.*;|access_log off;|" $D/nginx/conf/nginx.conf
echo "listen 127.0.0.1:${PORT};" > $D/nginx/conf/listen.conf
: > $D/nginx/conf/base_path.conf
chown -R admin:admin $D
systemctl reset-failed $SERVICES 2> /dev/null
systemctl start $SERVICES
systemctl enable $SERVICES
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/api/version | grep -qE "200" && break
	[ $I -eq 120 ] && echo "frigate: no answer on ${PORT}"
	sleep 1
done

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
