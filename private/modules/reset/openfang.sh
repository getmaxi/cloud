#!/bin/sh

if [ "$(id -u)" = "0" ]; then
	echo "You should not be root"
	exit 0
fi

echo "#Reset openfang##################"
AITOKEN="openfang.$(pwgen -s 32 1)"
D=/disk/admin/.openfang
systemctl stop openfang.service
rm -rf /disk/admin/modules/openfang $D
mkdir /disk/admin/modules/openfang
cd /disk/admin/modules/openfang
openfang init
# The model of all its agents: ours, its key is read from the .env of its home. Not named OPENAI_API_KEY: it would
# also send the texts to memorize to OpenAI (embeddings)
sed -i "/^\[default_model\]/,/^api_key_env/c\\
[default_model]\\
provider = \"openai\"\\
model = \"_chat_\"\\
api_key_env = \"MAXI_API_KEY\"\\
base_url = \"http://127.0.0.1:8093/v1\"" $D/config.toml
(umask 077; echo "MAXI_API_KEY=${AITOKEN}" > $D/.env)
echo "{\"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/openfang.json
systemctl start openfang.service
systemctl enable openfang.service

exit 0
