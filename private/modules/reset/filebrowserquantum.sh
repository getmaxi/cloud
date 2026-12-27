#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset filebrowserquantum##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/filebrowserquantum
PORT=8309

systemctl stop filebrowserquantum.service
rm -rf $D
mkdir -p $D/files $D/cache
# The admin of the cloud is logged in by the Remote-User header of Apache2 (mod_app), the account admin is for the others
cat > $D/config.yaml << EOF2
http:
  port: ${PORT}
  listen: 127.0.0.1
  externalUrl: https://filebrowserquantum.${PRIMARY}
server:
  cacheDir: $D/cache
  database:
    path: $D/filebrowser.db
  sources:
    - path: $D/files
      name: files
      config:
        defaultEnabled: true
        # Without it a new user, the admin included, can only view and download
        defaultPermissions:
          view: true
          download: true
          modify: true
          create: true
          delete: true
auth:
  key: $(pwgen -s 48 1)
  methods:
    password:
      enabled: true
      signup: false
      adminUsername: admin
      adminPassword: ${PASSWD}
    proxy:
      enabled: true
      header: Remote-User
      groupsClaim: X-Groups
      adminGroup: admins
userDefaults:
  account:
    permissions:
      share: true
EOF2
chmod 600 $D/config.yaml
chown -R admin:admin $D
systemctl reset-failed filebrowserquantum.service 2> /dev/null
systemctl start filebrowserquantum.service
systemctl enable filebrowserquantum.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/health | grep -qE "200" && break
	[ $I -eq 120 ] && echo "filebrowserquantum: no answer on ${PORT}"
	sleep 1
done
echo "{\"username\":\"admin\", \"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/filebrowserquantum.json
chown admin:admin /disk/admin/modules/_config_/filebrowserquantum.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
