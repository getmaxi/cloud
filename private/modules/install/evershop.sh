#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# As the official image (docker/Dockerfile): a project with the npm package, then evershop build (storefront and admin bundles
# in .evershop). Uploads (media) in /disk/admin/modules/evershop
rm -rf $DIR
mkdir -p $DIR
cd $DIR
cat > package.json << EOF2
{
	"name": "evershop-maxi",
	"version": "0.0.0",
	"private": true,
	"type": "module",
	"license": "GPL-3.0",
	"scripts": {
		"build": "evershop build",
		"start": "evershop start"
	}
}
EOF2
npm install "@evershop/evershop@${VERSION#v}" --save-exact --no-audit --no-fund || exit 1
mkdir -p config themes extensions public
npm run build || exit 1
[ -d .evershop/build ] || exit 1
ln -sf /disk/admin/modules/evershop/media media
