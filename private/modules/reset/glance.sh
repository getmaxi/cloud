#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset glance##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
D=/disk/admin/modules/glance
PORT=8302

# No account: the page is behind the permissions of the module. The user edits glance.yml, reloaded by glance
systemctl stop glance.service
rm -rf $D
mkdir -p $D
cat > $D/glance.yml << EOF2
server:
  host: 127.0.0.1
  port: ${PORT}
  proxied: true
pages:
  - name: Home
    columns:
      - size: small
        widgets:
          - type: calendar
          - type: server-stats
            servers:
              - type: local
                name: ${CLOUDNAME}
      - size: full
        widgets:
          - type: search
            search-engine: duckduckgo
          - type: hacker-news
          - type: rss
            title: Self-hosting
            limit: 10
            feeds:
              - url: https://selfh.st/rss/
      - size: small
        widgets:
          - type: releases
            repositories:
              - glanceapp/glance
EOF2
chown -R admin:admin $D
systemctl reset-failed glance.service 2> /dev/null
systemctl start glance.service
systemctl enable glance.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/ | grep -qE "200" && break
	[ $I -eq 120 ] && echo "glance: no answer on ${PORT}"
	sleep 1
done

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
