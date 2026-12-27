#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset documenso##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
EMAIL="admin@${PRIMARY}"
PASSWD="$(pwgen -s -c -n 15 1)-"
DBPASS=$(pwgen -s 16 1)
D=/disk/admin/modules/documenso
M=/usr/local/modules/documenso
PORT=8328

# It wants a special character
systemctl stop documenso.service
export PGPASSWORD=$(jq -r ".password // empty" /disk/admin/modules/_config_/postgresql.json 2> /dev/null)
su postgres -c "psql" << EOF2
DROP DATABASE IF EXISTS documensodb;
DROP USER IF EXISTS documensouser;
CREATE USER documensouser WITH ENCRYPTED PASSWORD '${DBPASS}';
CREATE DATABASE documensodb OWNER documensouser;
\q
EOF2
rm -rf $D
mkdir -p $D
# The certificate that signs the documents
CERTPASS=$(pwgen -s 24 1)
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/CN=documenso.${PRIMARY}" -keyout $D/key.pem -out $D/cert.pem 2> /dev/null
openssl pkcs12 -export -legacy -inkey $D/key.pem -in $D/cert.pem -out $D/cert.p12 -passout pass:${CERTPASS}
rm -f $D/key.pem $D/cert.pem
cat > $D/env << EOF2
NODE_ENV=production
HOSTNAME=127.0.0.1
HOST=127.0.0.1
PORT=${PORT}
NEXTAUTH_SECRET=$(pwgen -s 48 1)
NEXT_PRIVATE_ENCRYPTION_KEY=$(pwgen -s 48 1)
NEXT_PRIVATE_ENCRYPTION_SECONDARY_KEY=$(pwgen -s 48 1)
NEXT_PUBLIC_WEBAPP_URL=https://documenso.${PRIMARY}
NEXT_PRIVATE_INTERNAL_WEBAPP_URL=http://127.0.0.1:${PORT}
NEXT_PRIVATE_DATABASE_URL=postgresql://documensouser:${DBPASS}@127.0.0.1:5432/documensodb
NEXT_PRIVATE_DIRECT_DATABASE_URL=postgresql://documensouser:${DBPASS}@127.0.0.1:5432/documensodb
NEXT_PRIVATE_SIGNING_TRANSPORT=local
NEXT_PRIVATE_SIGNING_LOCAL_FILE_PATH=$D/cert.p12
NEXT_PRIVATE_SIGNING_PASSPHRASE=${CERTPASS}
NEXT_PUBLIC_UPLOAD_TRANSPORT=database
NEXT_PRIVATE_SMTP_TRANSPORT=smtp-auth
NEXT_PRIVATE_SMTP_HOST=127.0.0.1
NEXT_PRIVATE_SMTP_PORT=25
NEXT_PRIVATE_SMTP_UNSAFE_IGNORE_TLS=true
NEXT_PRIVATE_SMTP_FROM_NAME=Documenso
NEXT_PRIVATE_SMTP_FROM_ADDRESS=documenso@${PRIMARY}
NEXT_PRIVATE_JOBS_PROVIDER=local
DOCUMENSO_DISABLE_TELEMETRY=true
EOF2
chmod 600 $D/env
chown -R admin:admin $D
su admin -c "cd $M && set -a && . $D/env && npx prisma migrate deploy --schema packages/prisma/schema.prisma" > $D/install.log 2>&1 || echo "documenso: migration failed, see $D/install.log"
systemctl reset-failed documenso.service 2> /dev/null
systemctl start documenso.service
systemctl enable documenso.service
for I in $(seq 90); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/api/health | grep -qE "200" && break
	[ $I -eq 90 ] && echo "documenso: no answer on ${PORT}"
	sleep 1
done
jq -n --arg n "${CLOUDNAME}" --arg e "${EMAIL}" --arg p "${PASSWD}" '{name:$n, email:$e, password:$p}' | \
	curl -s -o $D/signup.log -H "Content-Type: application/json" -H "Origin: https://documenso.${PRIMARY}" -d @- http://127.0.0.1:${PORT}/api/auth/email-password/signup
# This account is the admin, its email is not to be confirmed, and nobody else signs up
su postgres -c "psql -q documensodb" << EOF2
UPDATE "User" SET "emailVerified" = now(), roles = '{USER,ADMIN}' WHERE email = '${EMAIL}';
EOF2
[ "$(su postgres -c "psql -tA documensodb -c \"SELECT COUNT(*) FROM \\\"User\\\" WHERE email = '${EMAIL}'\"")" = 1 ] || echo "documenso: admin account failed, see $D/signup.log"
echo "NEXT_PUBLIC_DISABLE_SIGNUP=true" >> $D/env
systemctl restart documenso.service
echo "{\"email\":\"${EMAIL}\", \"password\":\"${PASSWD}\", \"dbname\":\"documensodb\", \"dbuser\":\"documensouser\", \"dbpass\":\"${DBPASS}\"}" > /disk/admin/modules/_config_/documenso.json
chown admin:admin /disk/admin/modules/_config_/documenso.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
