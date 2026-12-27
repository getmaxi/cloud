#!/bin/sh

if [ "$(id -u)" != "0" ]; then
	echo "You need to be root"
	exit 0
fi

echo "#Reset jupyterlab##################"
PASSWD=$(pwgen -s -c -n 16 1)
D=/disk/admin/modules/jupyterlab
M=/usr/local/modules/jupyterlab
PORT=8359

systemctl stop jupyterlab.service
rm -rf $D
mkdir -p $D/notebooks $D/config
HASH=$($M/bin/python -c 'import sys; from jupyter_server.auth import passwd; print(passwd(sys.argv[1]))' "${PASSWD}")
cat > $D/config/jupyter_server_config.py << EOF2
c.ServerApp.ip = "127.0.0.1"
c.ServerApp.port = ${PORT}
c.ServerApp.port_retries = 0
c.ServerApp.open_browser = False
c.ServerApp.root_dir = "$D/notebooks"
c.ServerApp.allow_remote_access = True
c.ServerApp.trust_xheaders = True
c.PasswordIdentityProvider.hashed_password = "${HASH}"
c.PasswordIdentityProvider.password_required = True
c.IdentityProvider.token = ""
EOF2
chmod 600 $D/config/jupyter_server_config.py
chmod 600 $D/env
chown -R admin:admin $D
systemctl reset-failed jupyterlab.service 2> /dev/null
systemctl start jupyterlab.service
systemctl enable jupyterlab.service
for I in $(seq 60); do
	curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/login | grep -qE "200" && break
	[ $I -eq 60 ] && echo "jupyterlab: no answer on ${PORT}"
	sleep 1
done
echo "{\"password\":\"${PASSWD}\"}" > /disk/admin/modules/_config_/jupyterlab.json
chown admin:admin /disk/admin/modules/_config_/jupyterlab.json

echo "{ \"a\":\"status\", \"module\":\"$(basename $0 .sh)\", \"state\":\"finish\" }" | websocat -1 ws://localhost:8094
