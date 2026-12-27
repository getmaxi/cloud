#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset opensign##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD=$(pwgen -s -c -n 16 1)
DBPASS=$(pwgen -s 16 1)
MASTERKEY=$(pwgen -s 32 1)
D=/disk/admin/modules/opensign
M=/usr/local/modules/opensign
PORT=8403

systemctl stop opensign.service
MONGOPASS=$(jq -r ".password" /disk/admin/modules/_config_/mongodb.json)
systemctl start mongodb.service
for I in $(seq 30); do
	mongosh --quiet --host 127.0.0.1 -u admin --password="$MONGOPASS" --authenticationDatabase admin --eval "rs.status().myState" 2> /dev/null | grep -q "^1$" && break
	sleep 1
done
mongosh --quiet --host 127.0.0.1 -u admin --password="$MONGOPASS" --authenticationDatabase admin > /dev/null << EOF2
use opensign
// dropDatabase needs dbAdminAnyDatabase (not a role of admin): the collections, one by one
db.getCollectionNames().forEach(function (c) { db.getCollection(c).drop() })
if (db.getUser("opensignuser")) db.dropUser("opensignuser")
db.createUser({ user: "opensignuser", pwd: "${DBPASS}", roles: [{ role: "readWrite", db: "opensign" }, { role: "dbAdmin", db: "opensign" }] })
EOF2

rm -rf $D
mkdir -p $D/server $D/cert
# The server reads and writes in its working directory: links, but the folders of the documents
for F in $M/server/*; do
	ln -s "$F" $D/server/
done
rm $D/server/files $D/server/exports $D/server/pdfFile
cp -a $M/server/files $M/server/exports $M/server/pdfFile $D/server/
# The certificate of the signatures, in the old format read by node-forge
CERTPASS=$(pwgen -s 24 1)
openssl req -x509 -newkey rsa:2048 -sha256 -days 7300 -nodes -keyout $D/cert/key.pem -out $D/cert/cert.pem -subj "/CN=OpenSign ${CLOUDNAME}/O=${PRIMARY}" 2> /dev/null
openssl pkcs12 -export -legacy -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 -inkey $D/cert/key.pem -in $D/cert/cert.pem -out $D/cert/cert.p12 -passout pass:"$CERTPASS" || echo "opensign: certificate failed"
cat > $D/env << EOF2
HOME=$D
NODE_ENV=production
PORT=${PORT}
APP_ID=opensign
MASTER_KEY=${MASTERKEY}
MONGODB_URI=mongodb://opensignuser:${DBPASS}@127.0.0.1:27017/opensign
PARSE_MOUNT=/app
SERVER_URL=https://opensign.${PRIMARY}/api/app
PUBLIC_URL=https://opensign.${PRIMARY}
USE_LOCAL=true
SMTP_ENABLE=true
SMTP_HOST=127.0.0.1
SMTP_PORT=25
SMTP_USER_EMAIL=opensign@${PRIMARY}
PFX_BASE64=$(base64 -w 0 $D/cert/cert.p12)
PASS_PHRASE=${CERTPASS}
EOF2
chown -R admin:admin $D
chmod 600 $D/env $D/cert/*
systemctl reset-failed opensign.service 2> /dev/null
systemctl start opensign.service
systemctl enable opensign.service
for I in $(seq 120); do
	curl -s http://127.0.0.1:${PORT}/ | grep -q "running" && break
	[ $I -eq 120 ] && echo "opensign: no answer on ${PORT}"
	sleep 1
done
# Its tables are created after the start, by parse-dbtool: retried until they exist
jq -n --arg n "${CLOUDNAME}" --arg e "${EMAIL}" --arg p "${PASSWD}" --arg tz "$(timedatectl show -P Timezone)" '{userDetails:{name:$n, email:$e, password:$p, phone:"", company:$n, jobTitle:"Admin", timezone:$tz}}' > $D/admin.json
for I in $(seq 30); do
	curl -s -H "X-Parse-Application-Id: opensign" -H "Content-Type: application/json" -d @$D/admin.json http://127.0.0.1:${PORT}/app/functions/addadmin > $D/admin.log
	curl -s -H "X-Parse-Application-Id: opensign" -H "Content-Type: application/json" -d '{}' http://127.0.0.1:${PORT}/app/functions/checkadminexist | grep -q '"exist"' && break
	[ $I -eq 30 ] && echo "opensign: admin account failed: $(head -c 300 $D/admin.log)"
	sleep 3
done
rm -f $D/admin.json $D/admin.log
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"opensign\", \"dbuser\":\"opensignuser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/opensign.json
chown admin:admin /disk/admin/modules/_config_/opensign.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
