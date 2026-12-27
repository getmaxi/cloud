#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset libretranslate##################"
D=/disk/admin/modules/libretranslate
PORT=8357

systemctl stop libretranslate.service
rm -rf $D
mkdir -p $D/db
cat > $D/env << EOF2
HOME=$D
XDG_DATA_HOME=$D/data
XDG_CACHE_HOME=$D/cache
LT_HOST=127.0.0.1
LT_PORT=${PORT}
# Two models of about 100 MB for each language: comma separated list, all of them if empty
LT_LOAD_ONLY=en,es,fr,de,it,pt,zh,ja
LT_UPDATE_MODELS=false
LT_THREADS=2
LT_SHARED_STORAGE=memory://
EOF2
chmod 600 $D/env
chown -R admin:admin $D
# No account. The models are downloaded by the first start
systemctl reset-failed libretranslate.service 2> /dev/null
systemctl start libretranslate.service
systemctl enable libretranslate.service
for I in $(seq 600); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/languages | grep -qE "200" && break
	[ $I -eq 600 ] && echo "libretranslate: no answer on ${PORT}"
	sleep 1
done

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
