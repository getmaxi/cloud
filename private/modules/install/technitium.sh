#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# The portable archive (always the last version) with an asp.net runtime in $DIR/dotnet
cd /home/ai/build
[ -f dotnet-install.sh ] || wget -nv https://dot.net/v1/dotnet-install.sh
DN=/home/ai/build/cache/dotnet
export DOTNET_ROOT=$DN DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1 PATH=$DN:$PATH
WGET https://download.technitium.com/dns/DnsServerPortable.tar.gz technitium-${VERSION}.tar.gz
rm -rf $DIR
mkdir -p $DIR
tar -xzf technitium-${VERSION}.tar.gz -C $DIR || exit 1
NET=$(jq -r '.runtimeOptions | (.frameworks // [.framework])[0].version' $DIR/DnsServerApp.runtimeconfig.json | cut -d. -f1,2)
bash /home/ai/build/dotnet-install.sh --channel $NET --runtime aspnetcore --install-dir $DIR/dotnet || exit 1
ln -sfn /disk/admin/modules/technitium/config $DIR/config
[ -f $DIR/DnsServerApp.dll ] || exit 1
