#!/bin/sh

helper() {
echo "*******************************************************"
echo "Usage for proprietary [-h]"
echo "h:	Print this usage and exit"
exit 0
}

while getopts h opt; do
	case "$opt" in
		h) helper;;
	esac
done

echo "################################"
echo "Install: Proprietary AI"
echo "################################"
curl -fsSL https://downloads.claude.ai/keys/claude-code.asc -o /etc/apt/keyrings/claude-code.asc
echo "deb [arch=arm64 signed-by=/etc/apt/keyrings/claude-code.asc] https://downloads.claude.ai/claude-code/apt/stable stable main" > /etc/apt/sources.list.d/claude-code.list
apt-get update
apt-get install -y claude-code

cd /home/ai/build
curl -fsSL -o codex.sh https://chatgpt.com/codex/install.sh
echo N | setsid -w sh codex.sh
# The installer keeps the binary in ~/.codex/packages: codexRun() of _core_/ai/aiEngine.inc runs /usr/local/bin/codex
CODEX=$(find "$HOME/.codex/packages" -path "*/bin/codex" -type f | sort -V | tail -n 1)
install -m 755 "$CODEX" /usr/local/bin/codex
