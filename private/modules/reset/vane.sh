#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset vane##################"
AITOKEN="vane.$(pwgen -s 32 1)"
D=/disk/admin/modules/vane
M=/usr/local/modules/vane
PORT=8352

systemctl stop vane.service
rm -rf $D
mkdir -p $D/data $D/uploads
cat > $D/env << EOF2
NODE_ENV=production
HOME=$D
HOSTNAME=127.0.0.1
PORT=${PORT}
DATA_DIR=$M
SEARXNG_API_URL=http://127.0.0.1:8111
EOF2
chmod 600 $D/env
# No account. The provider is there, so its first page doesn't ask for one; the embeddings are done by its own local model
cat > $D/data/config.json << EOF2
{
	"version": 1,
	"setupComplete": true,
	"preferences": {},
	"personalization": {},
	"modelProviders": [
		{
			"id": "$(cat /proc/sys/kernel/random/uuid)",
			"name": "mAxI",
			"type": "openai",
			"chatModels": [{ "name": "mAxI", "key": "_chat_" }],
			"embeddingModels": [],
			"config": { "apiKey": "${AITOKEN}", "baseURL": "http://127.0.0.1:8093/v1" },
			"hash": ""
		}
	],
	"search": { "searxngURL": "http://127.0.0.1:8111" }
}
EOF2
chmod 600 $D/data/config.json
chown -R admin:admin $D
# It reads the results of SearXNG as json
grep -q '^    - json' /disk/admin/modules/searxng/settings.yml || {
	sed -i 's/^    - html$/&\n    - json/' /disk/admin/modules/searxng/settings.yml
	systemctl try-restart searxng.service
}
systemctl reset-failed vane.service 2> /dev/null
systemctl start vane.service
systemctl enable vane.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/ | grep -qE "200|307|302" && break
	[ $I -eq 60 ] && echo "vane: no answer on ${PORT}"
	sleep 1
done
echo "{\"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/vane.json
chown admin:admin /disk/admin/modules/_config_/vane.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
