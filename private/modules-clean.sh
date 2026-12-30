#!/bin/sh

helper() {
echo "*******************************************************"
echo "Usage for modules-clean [-h] [-n] dir..."
echo "Removes what a module doesn't need to run from its folder(s): source maps, node_modules docs/tests, native"
echo "binaries of other platforms, build caches, ruby gem archives and build objects, venv headers, object files."
echo "Then compiles its Python files (.pyc), for a faster start"
echo "n:	Dry run: print the size that would be removed, change nothing"
echo "h:	Print this usage and exit"
exit 0
}

DRY=0
while getopts hn opt; do
	case "$opt" in
		h) helper;;
		n) DRY=1;;
	esac
done
shift $((OPTIND - 1))

# Deletes (or measures with -n) the paths found by find "$@" -print0
clean() {
	if [ $DRY = 1 ]; then
		find "$@" -print0 | du -cb --files0-from=- 2> /dev/null | tail -n 1 | cut -f 1
	else
		find "$@" -print0 | xargs -0 -r rm -rf
		echo 0
	fi
}

# compilePython dir: .pyc of the virtual environments of the module, then of its own sources. uv doesn't write them, and the image is
# read-only for the app: python would compile everything again at each wake (baserow: 28 s to start, 15 s with them)
compilePython() {
	FIRST=""
	for V in $(find "$1" -maxdepth 6 -name pyvenv.cfg -printf '%h\n' 2> /dev/null); do
		[ -x "$V/bin/python" ] || continue
		"$V/bin/python" -m compileall -q -j 0 "$V/lib" > /dev/null 2>&1
		[ -n "$FIRST" ] || FIRST="$V/bin/python"
	done
	[ -z "$FIRST" ] || "$FIRST" -m compileall -q -j 0 -x '/(site-packages|node_modules)/' "$1" > /dev/null 2>&1
}

TOTAL=0
for D in "$@"; do
	echo "Cleaning $D"
	# Never through a symlink (writable data on /disk), never _core_
	[ -d "$D" ] && [ ! -L "$D" ] || continue
	[ "$(basename "$D")" = "_core_" ] && continue
	S=0
	# Source maps (but the Meteor server bundles, which load theirs at start: rocketchat) and node_modules documentation, tests, CI files
	S=$((S + $(clean "$D" -type f -name "*.map" ! -path "*/programs/server/*")))
	# Documents by their name: HISTORY* also matched code (history.js of the history package, blueprintjs icons) and *.md what an
	# app reads (AGENTS.md, SKILL.md and prompts: openclaw didn't answer without its templates)
	N="(README|CHANGELOG|CHANGES|HISTORY|CONTRIBUTING|SECURITY|CODE_OF_CONDUCT|GOVERNANCE|MIGRATION|UPGRADING)"
	S=$((S + $(clean "$D" -regextype posix-extended -type f -path "*/node_modules/*" \( -regex ".*/$N" -o -iregex ".*/$N([._-][a-z_-]+)?\.(md|markdown|txt|rst)" \))))
	S=$((S + $(clean "$D" -type d -path "*/node_modules/*" \( -name __tests__ -o -name .github -o -name coverage \) -prune)))
	# Native addons of other platforms (prebuilds/<platform>, esbuild/swc/... platform packages)
	S=$((S + $(clean "$D" -type d -path "*/node_modules/*/prebuilds/*" ! -name "linux-arm64*" -prune)))
	S=$((S + $(clean "$D" -type d -path "*/node_modules/*" \( -name "*-darwin-*" -o -name "*-win32-*" -o -name "*-linux-x64*" -o -name "*-linux-arm-*" -o -name "*-musl*" -o -name "*-freebsd-*" -o -name "*-android-*" \) -prune)))
	# The same for those with their own layout: onnxruntime (bin/napi-v6/win32, linux/x64), temporal (releases/x86_64-...), uWebSockets
	S=$((S + $(clean "$D" -type d -path "*/node_modules/*" \( -path "*/onnxruntime-node/bin/napi-v*/win32" -o -path "*/onnxruntime-node/bin/napi-v*/darwin" -o -path "*/onnxruntime-node/bin/napi-v*/linux/x64" \) -prune)))
	S=$((S + $(clean "$D" -type d -path "*/node_modules/@temporalio/core-bridge/releases/*" ! -name "aarch64-unknown-linux-*" -prune)))
	S=$((S + $(clean "$D" -type f -path "*/node_modules/*" -name "uws_*.node" ! -name "uws_linux_arm64_*")))
	# Caches of the builds (webpack, turbopack), not read by next start
	S=$((S + $(clean "$D" -type d \( -path "*/.next/cache/webpack" -o -path "*/.next/cache/turbopack" -o -path "*/node_modules/.cache/webpack" \) -prune)))
	# C/C++ sources and objects of node-gyp builds (the .node is in build/Release)
	S=$((S + $(clean "$D" -type d -path "*/node_modules/*/build/Release/obj*" -prune)))
	S=$((S + $(clean "$D" -type d -path "*/node_modules/*/build/Release/.deps" -prune)))
	# Ruby: gem archives (installed copies are in gems/), build trees of the native extensions
	# Only vendor/bundle/ruby/<version>/cache: in -path, * also matches "/", which removed the lib/**/cache folders of the gems
	# (sprockets/cache, active_support/cache: discourse, huginn, maybe broken)
	S=$((S + $(clean "$D" -type d -regex ".*/vendor/bundle/ruby/[^/]*/cache" -prune)))
	S=$((S + $(clean "$D" -type f -path "*/vendor/bundle/ruby/*/gems/*/ext/*" \( -name "*.o" -o -name "Makefile" -o -name "mkmf.log" \))))
	# Python venv headers (pip only needs them to build)
	[ -f "$D/pyvenv.cfg" ] && [ -d "$D/include" ] && S=$((S + $(clean "$D/include" -maxdepth 0)))
	# Objects and static libraries
	S=$((S + $(clean "$D" -type f \( -name "*.o" -o -name "*.a" -o -name "*.la" \))))
	[ $DRY = 1 ] && printf "%-24s %6s MB\n" "$(basename "$D")" $((S / 1048576))
	[ $DRY = 1 ] || compilePython "$D"
	TOTAL=$((TOTAL + S))
done
[ $DRY = 1 ] && echo "Total: $((TOTAL / 1048576)) MB"
exit 0
