#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# erlang-dev: the leex include of parsetools (floki), erlang-syntax-tools: x509, erlang-xmerl: sweet_xml
apt-get -y install elixir erlang-dev erlang-syntax-tools erlang-xmerl
