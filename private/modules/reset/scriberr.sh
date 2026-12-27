#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset scriberr##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
PASSWD=$(pwgen -s -c -n 16 1)
AITOKEN="scriberr.$(pwgen -s 32 1)"
D=/disk/admin/modules/scriberr
M=/usr/local/modules/scriberr
PORT=8348

systemctl stop scriberr.service
rm -rf $D
mkdir -p $D/data $D/data/uploads $D/data/transcripts
cat > $D/env << EOF2
APP_ENV=production
HOME=$D
HOST=127.0.0.1
PORT=${PORT}
ALLOWED_ORIGINS=https://scriberr.${PRIMARY}
DATABASE_PATH=$D/data/scriberr.db
JWT_SECRET_FILE=$D/data/jwt_secret
UPLOAD_DIR=$D/data/uploads
TRANSCRIPTS_DIR=$D/data/transcripts
# WhisperX and PyAnnote of the image, never updated. The models come at the first transcription
WHISPERX_ENV=$M/env
PATH=$M/bin:/usr/local/bin:/usr/bin:/bin
UV_NO_SYNC=1
UV_FROZEN=1
UV_CACHE_DIR=$D/cache
SECURE_COOKIES=false
EOF2
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed scriberr.service 2> /dev/null
systemctl start scriberr.service
systemctl enable scriberr.service
for I in $(seq 90); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/health | grep -qE "200" && break
	[ $I -eq 90 ] && echo "scriberr: no answer on ${PORT}"
	sleep 1
done
# Only the first account can register
jq -n --arg n "${CLOUDNAME}" --arg p "${PASSWD}" '{username:$n, password:$p, confirmPassword:$p}' | \
	curl -s -o $D/signup.log -w '%{http_code}' -H "Content-Type: application/json" -d @- http://127.0.0.1:${PORT}/api/v1/auth/register | grep -q 20 || echo "scriberr: admin account failed, see $D/signup.log"
TOKEN=$(jq -r ".token // empty" $D/signup.log)
jq -n --arg t "${AITOKEN}" '{provider:"openai", openai_base_url:"http://127.0.0.1:8093/v1", api_key:$t, is_active:true}' | \
	curl -sf -o /dev/null -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d @- http://127.0.0.1:${PORT}/api/v1/llm/config || echo "scriberr: AI provider failed"
echo "{\"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/scriberr.json
chown admin:admin /disk/admin/modules/_config_/scriberr.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
