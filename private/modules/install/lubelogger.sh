#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

cd /home/ai/build
[ -f dotnet-install.sh ] || wget -nv https://dot.net/v1/dotnet-install.sh
DN=/home/ai/build/cache/dotnet
export DOTNET_ROOT=$DN DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1 PATH=$DN:$PATH
bash dotnet-install.sh --channel 10.0 --install-dir $DN || exit 1
B=/home/ai/build/$MODULE
FILE=lubelogger-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/hargata/lubelog/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
rm -rf $DIR
dotnet publish CarCareTracker.csproj -c Release -o $DIR || exit 1
bash /home/ai/build/dotnet-install.sh --channel 10.0 --runtime aspnetcore --install-dir $DIR/dotnet || exit 1
[ -d $DIR/data ] && mv $DIR/data $DIR/data.bak
ln -sfn /disk/admin/modules/lubelogger/data $DIR/data
[ -f $DIR/CarCareTracker.dll ] || exit 1
