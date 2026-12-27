#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset surfsense##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PRIMARY="${CLOUDNAME}.maxi.cloud"
AITOKEN="surfsense.$(pwgen -s 32 1)"
D=/disk/admin/modules/surfsense
M=/usr/local/modules/surfsense/surfsense_local/backend
PORT=8418

systemctl stop surfsense.service surfsenseingest.service surfsensestudio.service surfsenseplugins.service
rm -rf $D
mkdir -p $D/data
# Its AI by aiRouting: the token has to be known before the first call
echo "{\"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/surfsense.json
chown admin:admin /disk/admin/modules/_config_/surfsense.json
cat > $D/env << EOF2
HOME=$D
PATH=$M/.venv/bin:/usr/local/bin:/usr/bin:/bin
PYTHONUNBUFFERED=1
PYTHONDONTWRITEBYTECODE=1
OPENBLAS_NUM_THREADS=1
HF_HUB_OFFLINE=1
SURFSENSE_LOCAL_HOST=127.0.0.1
SURFSENSE_LOCAL_PORT=$PORT
SURFSENSE_LOCAL_PUBLIC_PORT=443
SURFSENSE_LOCAL_CORS_ORIGINS=
SURFSENSE_LOCAL_DATA_DIR=$D/data
SURFSENSE_LOCAL_MODELS_DIR=$M/models
SURFSENSE_LOCAL_SECRET=$(pwgen -s 43 1)
SURFSENSE_LOCAL_SIGNED_REGISTRY=1
EOF2
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed surfsense.service 2> /dev/null
systemctl start surfsense.service
for I in $(seq 120); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/health | grep -q "200" && break
	[ $I -eq 120 ] && echo "surfsense: no answer on ${PORT}"
	sleep 1
done
# The first screen: the connection to aiRouting, its chat model, wizard done
ID=$(jq -n --arg k "${AITOKEN}" '{label:"aiRouting", base_url:"http://127.0.0.1:8093/v1", api_key:$k, allow_unverified:true}' | curl -s -H "Content-Type: application/json" -d @- http://127.0.0.1:${PORT}/llm/connections | tee $D/setup.log | jq -r ".id // empty")
[ -n "$ID" ] || echo "surfsense: connection to aiRouting failed, see $D/setup.log"
jq -n --argjson i "${ID:-0}" '{provider:"openai_compatible", connection_id:$i, name:"_chat_", allow_unlisted:true}' | curl -s -o $D/setup.log -w '%{http_code}' -X PUT -H "Content-Type: application/json" -d @- http://127.0.0.1:${PORT}/llm/selection/text_gen | grep -q 200 || echo "surfsense: model failed, see $D/setup.log"
curl -s -o $D/setup.log -w '%{http_code}' -X POST http://127.0.0.1:${PORT}/llm/onboarding | grep -q 200 || echo "surfsense: wizard failed, see $D/setup.log"
systemctl start surfsenseingest.service surfsensestudio.service surfsenseplugins.service
systemctl enable surfsense.service surfsenseingest.service surfsensestudio.service surfsenseplugins.service
chown admin:admin /disk/admin/modules/_config_/surfsense.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
