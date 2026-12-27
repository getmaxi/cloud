#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset mealie##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
AITOKEN="mealie.$(pwgen -s 32 1)"
D=/disk/admin/modules/mealie
PORT=8354

systemctl stop mealie.service
rm -rf $D
mkdir -p $D/data
cat > $D/env << EOF2
PRODUCTION=true
HOME=$D
DATA_DIR=$D/data
DB_ENGINE=sqlite
API_HOST=127.0.0.1
API_PORT=${PORT}
BASE_URL=https://mealie.${PRIMARY}
ALLOW_SIGNUP=false
SMTP_HOST=smtp.${PRIMARY}
SMTP_PORT=25
SMTP_AUTH_STRATEGY=NONE
SMTP_FROM_NAME=Mealie
SMTP_FROM_EMAIL=mealie@${PRIMARY}
EOF2
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed mealie.service 2> /dev/null
systemctl start mealie.service
systemctl enable mealie.service
for I in $(seq 90); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/api/app/about | grep -qE "200" && break
	[ $I -eq 90 ] && echo "mealie: no answer on ${PORT}"
	sleep 1
done
# The default admin gets the name, the email and the password of the box
URL=http://127.0.0.1:${PORT}/api
TOKEN=$(curl -s -d "username=changeme@example.com" -d "password=MyPassword" $URL/auth/token | jq -r '.access_token')
ID=$(curl -s -H "Authorization: Bearer $TOKEN" $URL/users/self | jq -r '.id')
jq -n --arg p "${PASSWD}" '{currentPassword:"MyPassword", newPassword:$p}' | \
	curl -sf -o /dev/null -X PUT -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d @- $URL/users/password || echo "mealie: password not changed"
# The new password ends the session
TOKEN=$(curl -s -d "username=changeme@example.com" -d "password=${PASSWD}" $URL/auth/token | jq -r '.access_token')
curl -s -H "Authorization: Bearer $TOKEN" $URL/users/self | jq --arg n "${CLOUDNAME}" --arg e "${EMAIL}" '.username = $n | .fullName = $n | .email = $e' | \
	curl -sf -o /dev/null -X PUT -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d @- $URL/users/$ID || echo "mealie: admin account not renamed"
# AI provider of the group, for the recipes and their pictures
AIID=$(jq -n --arg t "${AITOKEN}" '{name:"mAxI", baseUrl:"http://127.0.0.1:8093/v1", apiKey:$t, model:"_chat_"}' | \
	curl -s -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d @- $URL/groups/ai-providers/providers | jq -r '.id // empty')
curl -s -H "Authorization: Bearer $TOKEN" $URL/groups/ai-providers/settings | jq --arg i "$AIID" '.defaultProviderId = $i | .imageProviderId = $i' | \
	curl -sf -o /dev/null -X PUT -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d @- $URL/groups/ai-providers/settings || echo "mealie: AI provider failed"
echo "{\"email\":\"${EMAIL}\", \"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/mealie.json
chown admin:admin /disk/admin/modules/_config_/mealie.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
