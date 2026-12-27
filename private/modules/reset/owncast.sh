#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset owncast##################"
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/owncast
PORT=8307

systemctl stop owncast.service
rm -rf $D
mkdir -p $D/data $D/logs $D/backups
# The admin page has only a basic authentication: Apache2 gives it for the admin of the cloud. Stream to rtmp://<box>:1935/live
KEY=$(pwgen -s 24 1)
echo "RequestHeader set Authorization \"Basic $(printf "admin:%s" "${PASSWD}" | base64 -w 0)\" \"expr=-n req('Remote-User') && %{REQUEST_URI} =~ m#^/(api/)?admin#\"" > $D/apache2.conf
chown -R admin:admin $D
chown root:root $D/apache2.conf
chmod 600 $D/apache2.conf
# The new secret, also when reset again
systemctl reload apache2.service
systemctl reset-failed owncast.service 2> /dev/null
systemctl start owncast.service
systemctl enable owncast.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/api/status | grep -qE "200" && break
	[ $I -eq 120 ] && echo "owncast: no answer on ${PORT}"
	sleep 1
done
# Not on the command line: such a key replaces the ones the admin adds in the page. abc123 is the password of a new database
setConfig() { # setting, value, password
	curl -s -u "admin:$3" -H "Content-Type: application/json" -d "{\"value\":$2}" http://127.0.0.1:${PORT}/api/admin/config/$1 | grep -q '"success":true' || echo "owncast: $1 not set"
}
setConfig streamkeys "[{\"key\":\"${KEY}\",\"comment\":\"mAxI.Cloud\"}]" abc123
setConfig adminpass "\"${PASSWD}\"" abc123
echo "{\"username\":\"admin\", \"password\":\"${PASSWD}\", \"streamkey\":\"${KEY}\"}" > /disk/admin/modules/_config_/owncast.json
chown admin:admin /disk/admin/modules/_config_/owncast.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
