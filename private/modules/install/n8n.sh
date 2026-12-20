#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# From scratch: npm init -y lists the node_modules of a previous run as dependencies
rm -rf $DIR
mkdir $DIR
cd $DIR
npm init -y
# The version of the json: the latest one fails on a peer dependency conflict (ERESOLVE, langchain)
npm install n8n@$VERSION || exit 1
