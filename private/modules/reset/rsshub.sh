#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset rsshub##################"
AITOKEN="rsshub.$(pwgen -s 32 1)"
D=/disk/admin/modules/rsshub
PORT=8353

systemctl stop rsshub.service
rm -rf $D
mkdir -p $D
cat > $D/env << EOF2
NODE_ENV=production
NODE_OPTIONS=--max-http-header-size=32768
HOME=$D
LISTEN_INADDR_ANY=0
PORT=${PORT}
CACHE_TYPE=redis
REDIS_URL=redis://127.0.0.1:6379/24
CHROMIUM_EXECUTABLE_PATH=/usr/bin/chromium
NO_LOGFILES=true
OPENAI_API_ENDPOINT=http://127.0.0.1:8093/v1
OPENAI_API_KEY=${AITOKEN}
OPENAI_MODEL=_chat_
EOF2
chmod 600 $D/env
chown -R admin:admin $D
# No account: feeds for the readers of the box
systemctl reset-failed rsshub.service 2> /dev/null
systemctl start rsshub.service
systemctl enable rsshub.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/healthz | grep -qE "200" && break
	[ $I -eq 60 ] && echo "rsshub: no answer on ${PORT}"
	sleep 1
done
echo "{\"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/rsshub.json
chown admin:admin /disk/admin/modules/_config_/rsshub.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
