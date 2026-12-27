#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset localdeepresearch##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PASSWD=$(pwgen -s -c -n 16 1)
AITOKEN="localdeepresearch.$(pwgen -s 32 1)"
D=/disk/admin/modules/localdeepresearch
PORT=8376

systemctl stop localdeepresearch.service
rm -rf $D
mkdir -p $D/data
cat > $D/env << EOF2
HOME=$D
LDR_DATA_DIR=$D/data
LDR_WEB_HOST=127.0.0.1
LDR_WEB_PORT=${PORT}
LDR_SEARCH_TOOL=searxng
LDR_SEARCH_ENGINE_WEB_SEARXNG_DEFAULT_PARAMS_INSTANCE_URL=http://127.0.0.1:8111
LDR_LLM_PROVIDER=openai_endpoint
LDR_LLM_OPENAI_ENDPOINT_URL=http://127.0.0.1:8093/v1
LDR_LLM_OPENAI_ENDPOINT_API_KEY=${AITOKEN}
LDR_LLM_MODEL=_chat_
EOF2
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed localdeepresearch.service 2> /dev/null
systemctl start localdeepresearch.service
systemctl enable localdeepresearch.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/auth/login | grep -qE "200" && break
	[ $I -eq 120 ] && echo "localdeepresearch: no answer on ${PORT}"
	sleep 1
done
# The database of an account is encrypted with its password: created by the registration page, closed after it
URL=http://127.0.0.1:${PORT}/auth/register
CSRF=$(curl -s -c $D/cookies -H "X-Forwarded-Proto: https" $URL | sed -n 's/.*name="csrf_token" value="\([^"]*\)".*/\1/p' | head -n 1)
COOKIES=$(sed 's/^#HttpOnly_//' $D/cookies | awk 'NF >= 7 {printf "%s=%s; ", $6, $7}')
CODE=$(curl -s -o $D/signup.log -w "%{http_code}" -H "X-Forwarded-Proto: https" -H "Cookie: ${COOKIES}" --data-urlencode "csrf_token=${CSRF}" --data-urlencode "username=${CLOUDNAME}" --data-urlencode "password=${PASSWD}" --data-urlencode "confirm_password=${PASSWD}" --data-urlencode "acknowledge=true" $URL)
[ "$CODE" = "302" ] || [ "$CODE" = "303" ] || echo "localdeepresearch: admin account failed ($CODE), see $D/signup.log"
rm $D/cookies
echo "LDR_APP_ALLOW_REGISTRATIONS=false" >> $D/env
systemctl restart localdeepresearch.service
echo "{\"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/localdeepresearch.json
chown admin:admin /disk/admin/modules/_config_/localdeepresearch.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
