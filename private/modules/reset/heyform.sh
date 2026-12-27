#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset heyform##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD="$(pwgen -s -c -n 15 1)_"
DBPASS=$(pwgen -s 16 1)
AITOKEN="heyform.$(pwgen -s 32 1)"
D=/disk/admin/modules/heyform
PORT=8372

systemctl stop heyform.service
MONGOPASS=$(jq -r ".password" /disk/admin/modules/_config_/mongodb.json)
# The replica set of the mongodb module, once it is primary
systemctl start mongodb.service
for I in $(seq 30); do
	mongosh --quiet --host 127.0.0.1 -u admin --password="$MONGOPASS" --authenticationDatabase admin --eval "rs.status().myState" 2> /dev/null | grep -q "^1$" && break
	sleep 1
done
mongosh --quiet --host 127.0.0.1 -u admin --password="$MONGOPASS" --authenticationDatabase admin > /dev/null << EOF2
use heyformdb
// dropDatabase needs dbAdminAnyDatabase (not a role of admin): the collections, one by one
db.getCollectionNames().forEach(function (c) { db.getCollection(c).drop() })
if (db.getUser("heyformuser")) db.dropUser("heyformuser")
db.createUser({ user: "heyformuser", pwd: "${DBPASS}", roles: [{ role: "readWrite", db: "heyformdb" }, { role: "dbAdmin", db: "heyformdb" }] })
EOF2
redis-cli -n 32 flushdb > /dev/null
rm -rf $D
mkdir -p $D/upload
cat > $D/env << EOF2
NODE_ENV=production
HOME=$D
APP_LISTEN_HOSTNAME=127.0.0.1
APP_LISTEN_PORT=${PORT}
APP_HOMEPAGE_URL=https://heyform.${PRIMARY}
TRUST_PROXY=true
SESSION_KEY=$(pwgen -s 32 1)
FORM_ENCRYPTION_KEY=$(pwgen -s 32 1)
INTEGRATION_ENCRYPTION_KEY=$(openssl rand -hex 32)
MONGO_URI=mongodb://heyformuser:${DBPASS}@127.0.0.1:27017/heyformdb?authSource=heyformdb
REDIS_HOST=127.0.0.1
REDIS_PORT=6379
REDIS_DB=32
VERIFY_USER_EMAIL=false
SMTP_HOST=127.0.0.1
SMTP_PORT=25
SMTP_SECURE=false
SMTP_IGNORE_CERT=true
SMTP_SERVERNAME=smtp.${PRIMARY}
SMTP_FROM=heyform@${PRIMARY}
OPENAI_BASE_URL=http://127.0.0.1:8093/v1
OPENAI_API_KEY=${AITOKEN}
OPENAI_GPT_MODEL=_chat_
EOF2
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed heyform.service 2> /dev/null
systemctl start heyform.service
systemctl enable heyform.service
for I in $(seq 90); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/login | grep -qE "200" && break
	[ $I -eq 90 ] && echo "heyform: no answer on ${PORT}"
	sleep 1
done
# The first account, then the registration is closed
jq -n --arg n "${CLOUDNAME}" --arg e "${EMAIL}" --arg p "${PASSWD}" '{query:"mutation signUp($input: SignUpInput!) { signUp(input: $input) }", variables:{input:{name:$n, email:$e, password:$p}}}' | \
	curl -s -D $D/headers -o $D/signup.log -H "Content-Type: application/json" -H "x-device-id: reset" -d @- http://127.0.0.1:${PORT}/graphql
grep -q '"signUp":true' $D/signup.log || echo "heyform: admin account failed, see $D/signup.log"
# Its first screen: a workspace. The cookies are for the https address: sent by hand
COOKIE=$(sed -n 's/^[Ss]et-[Cc]ookie: \([^;]*\);.*/\1/p' $D/headers | paste -sd ";")
jq -n --arg n "${CLOUDNAME}" '{query:"mutation createTeam($input: CreateTeamInput!) { createTeam(input: $input) }", variables:{input:{name:$n, projectName:$n}}}' | \
	curl -s -H "Cookie: $COOKIE" -o $D/signup.log -H "Content-Type: application/json" -H "x-device-id: reset" -d @- http://127.0.0.1:${PORT}/graphql
grep -q '"createTeam":"' $D/signup.log || echo "heyform: workspace failed, see $D/signup.log"
rm -f $D/headers
echo "APP_DISABLE_REGISTRATION=true" >> $D/env
systemctl restart heyform.service
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/heyform.json
chown admin:admin /disk/admin/modules/_config_/heyform.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
