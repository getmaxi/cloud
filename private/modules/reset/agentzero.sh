
#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset agentzero##################"
CLOUDNAME=$(jq -r ".info.name" /disk/admin/modules/_config_/_core_.json)
PASSWD=$(pwgen -s -B -c -y -n -r "\"\!\'\`\$@~#%^&*()+={[}]|:;<>?/" 12 1)

rm -rf /disk/admin/modules/agentzero
mkdir /disk/admin/modules/agentzero

EXISTING_CONTAINERS=$(docker ps -a --filter "label=ai.agent0.managed=true" --format "{{.ID}}")
if [ -n "$EXISTING_CONTAINERS" ]; then
	docker stop $EXISTING_CONTAINERS
	docker rm $EXISTING_CONTAINERS
fi

# From the image file of the install, never pulled
docker image inspect agent0ai/agent-zero:ready > /dev/null 2>&1 || docker load -q -i /usr/local/modules/agentzero/agent-zero.tar.zst

# Our AI, on the address of docker0 for the containers. Embeddings by the model inside the image
AITOKEN="agentzero.$(pwgen -s 32 1)"
AIURL="http://172.17.0.1:8093/v1"
mkdir -p /disk/admin/modules/agentzero/data
#cat > "$PP/data/settings.json" << EOF
#{ "mcp_servers": "{\n  \"mcpServers\": {\n    \"fli\": {\n      \"command\": \"python3\",\n      \"args\": [\"/tmp/test/bin/fli-mcp\"],\n      \"env\": {\n        \"PYTHONPATH\": \"/tmp/test/lib/python3.13/site-packages\",\n        \"PATH\": \"/tmp/test/bin:/usr/bin:/bin\"\n      }\n    }\n  }\n}" }
#EOF

mkdir -p /disk/admin/modules/agentzero/data/plugins/_model_config
cat > /disk/admin/modules/agentzero/data/plugins/_model_config/presets.yaml << EOF
- name: Default
  chat:
    provider: other
    name: _chat_
    api_base: $AIURL
    ctx_length: 200000
    ctx_history: 0.7
    vision: true
    max_embeds: 10
    rl_requests: 0
    rl_input: 0
    rl_output: 0
  utility:
    provider: other
    name: _chat_
    api_base: $AIURL
    ctx_length: 128000
    ctx_input: 0.7
    rl_requests: 0
    rl_input: 0
    rl_output: 0
  embedding:
    provider: huggingface
    name: sentence-transformers/all-MiniLM-L6-v2
    api_base: ''
- name: Efficiency
  chat:
    provider: openrouter
    name: z-ai/glm-5.2
    api_base: ''
    ctx_length: 128000
    ctx_history: 0.7
    vision: false
    max_embeds: 10
    rl_requests: 0
    rl_input: 0
    rl_output: 0
  utility:
    provider: openrouter
    name: deepseek/deepseek-v4-flash
    api_base: ''
  embedding:
    provider: huggingface
    name: sentence-transformers/all-MiniLM-L6-v2
    api_base: ''
- name: Power
  chat:
    provider: openrouter
    name: openai/gpt-5.6-sol
    api_base: ''
    ctx_length: 200000
    ctx_history: 0.7
    vision: true
    max_embeds: 10
    rl_requests: 0
    rl_input: 0
    rl_output: 0
  utility:
    provider: openrouter
    name: openai/gpt-5.6-luna
    api_base: ''
  embedding:
    provider: huggingface
    name: sentence-transformers/all-MiniLM-L6-v2
    api_base: ''
EOF

chown -R admin:admin /disk/admin/modules/agentzero/data
docker run -d --pull never --name agent-zero-container --label ai.agent0.managed=true --restart unless-stopped -p 127.0.0.1:8230:80 -v "/disk/admin/modules/agentzero/data:/a0/usr" -e AUTH_LOGIN="$CLOUDNAME" -e AUTH_PASSWORD="$PASSWD" -e API_KEY_OTHER="$AITOKEN" agent0ai/agent-zero:ready

echo "{\"username\":\"${CLOUDNAME}\", \"password\":\"${PASSWD}\", \"aiToken\":\"${AITOKEN}\"}" > /disk/admin/modules/_config_/agentzero.json
chown admin:admin /disk/admin/modules/_config_/agentzero.json

exit 0
