#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset trek##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
AITOKEN="trek.$(pwgen -s 32 1)"
D=/disk/admin/modules/trek
PORT=8351

systemctl stop trek.service
rm -rf $D
mkdir -p $D/data $D/uploads $D/uploads/files $D/uploads/covers $D/uploads/avatars $D/uploads/photos
cat > $D/env << EOF2
NODE_ENV=production
HOME=$D
HOST=127.0.0.1
PORT=${PORT}
ENCRYPTION_KEY=$(openssl rand -hex 32)
APP_URL=https://trek.${PRIMARY}
ALLOWED_ORIGINS=https://trek.${PRIMARY}
FORCE_HTTPS=false
COOKIE_SECURE=false
TRUST_PROXY=1
TZ=UTC
LOG_LEVEL=info
EOF2
cp $D/env $D/env.start
# The first start creates the admin with these two
cat >> $D/env << EOF2
ADMIN_EMAIL=${EMAIL}
ADMIN_PASSWORD=${PASSWD}
EOF2
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed trek.service 2> /dev/null
systemctl start trek.service
systemctl enable trek.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/api/health | grep -qE "200" && break
	[ $I -eq 60 ] && echo "trek: no answer on ${PORT}"
	sleep 1
done
mv $D/env.start $D/env
chmod 600 $D/env
# It asks for another password at the first login otherwise
sqlite3 $D/data/travel.db "UPDATE users SET must_change_password = 0"
# AI: reads the bookings and answers about a trip
URL=http://127.0.0.1:${PORT}/api
jq -n --arg e "${EMAIL}" --arg p "${PASSWD}" '{email:$e, password:$p}' | curl -s -c $D/cookies -o /dev/null -H "Content-Type: application/json" -H "X-Forwarded-Proto: https" -d @- $URL/auth/login
COOKIES=$(sed 's/^#HttpOnly_//' $D/cookies | awk 'NF >= 7 {printf "%s=%s; ", $6, $7}')
jq -n --arg t "${AITOKEN}" '{enabled:true, config:{provider:"openai", model:"_chat_", baseUrl:"http://127.0.0.1:8093/v1", apiKey:$t}}' | \
	curl -sf -o /dev/null -X PUT -H "Cookie: ${COOKIES}" -H "Content-Type: application/json" -d @- $URL/admin/addons/llm_parsing || echo "trek: AI provider failed"
rm $D/cookies
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/trek.json
chown admin:admin /disk/admin/modules/_config_/trek.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
