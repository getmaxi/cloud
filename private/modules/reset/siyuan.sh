#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset siyuan##################"
PASSWD=$(pwgen -s -c -n 16 1)
AITOKEN="siyuan.$(pwgen -s 32 1)"
D=/disk/admin/modules/siyuan
PORT=8349

systemctl stop siyuan.service
rm -rf $D
mkdir -p $D/workspace
# No account: one access code
cat > $D/env << EOF2
HOME=$D
SIYUAN_ACCESS_AUTH_CODE=${PASSWD}
SIYUAN_OPENAI_API_BASE_URL=http://127.0.0.1:8093/v1
SIYUAN_OPENAI_API_KEY=${AITOKEN}
SIYUAN_OPENAI_API_MODEL=_chat_
EOF2
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed siyuan.service 2> /dev/null
systemctl start siyuan.service
systemctl enable siyuan.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/check-auth | grep -qE "200" && break
	[ $I -eq 60 ] && echo "siyuan: no answer on ${PORT}"
	sleep 1
done
echo "{\"password\":\"${PASSWD}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/siyuan.json
chown admin:admin /disk/admin/modules/_config_/siyuan.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
