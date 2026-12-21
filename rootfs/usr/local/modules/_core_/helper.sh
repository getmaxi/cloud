#!/bin/sh

helper() {
echo "*******************************************************"
echo "Usage for helper [-a -h -l -L -m list -s -S] [action]"
echo "a:	Refresh Apache2"
echo "h:	Print this usage and exit"
echo "l:	List modules with service running"
echo "L:	List all modules"
echo "m m:	List only modules"
echo "s:	Suspend any idle module"
echo "S:	Force suspend all possible modules"
echo "z:	Start setup2"
exit 0
}

# RSS in MB of the processes of the units, child cgroups included (pages shared between processes counted in each)
rss() {
	KB=0
	for U in "$@"; do
		CG=$(systemctl show -P ControlGroup "$U")
		[ -n "$CG" ] || continue
		for P in $(find "/sys/fs/cgroup$CG" -name cgroup.procs -exec cat {} + 2> /dev/null); do
			R=$(awk '/^VmRSS:/ {print $2}' "/proc/$P/status" 2> /dev/null)
			KB=$((KB + ${R:-0}))
		done
	done
	echo $((KB / 1024))
}

ACTION="nothing"
MODULES=
while getopts ahlLm:sSz opt
do
	case "$opt" in
		a) ACTION="refresh-apache2";;
		h) helper;;
		l) ACTION="list";;
		L) ACTION="list-all";;
		m) ACTION="list-all";MODULES=$OPTARG;;
		s) ACTION="try-suspend";;
		S) ACTION="force-suspend";;
		z) ACTION="setup2";;
	esac
done

shift $((OPTIND -1))
if [ -n "$1" ]; then
	ACTION="$1"
fi

if [ "$ACTION" = "list" -o "$ACTION" = "list-all" ]; then
	C_RESET=$(printf '\033[0m')
	C_BOLD=$(printf '\033[1m')
	C_DIM=$(printf '\033[2m')
	C_GREEN=$(printf '\033[32m')
	C_CYAN=$(printf '\033[36m')
	C_YELLOW=$(printf '\033[33m')
	C_RED=$(printf '\033[31m')
	C_BLUE=$(printf '\033[34m')
	C_MAGENTA=$(printf '\033[35m')
	LINE="───────────────────────────────────────────────────────────────────────────"
	printf "${C_BOLD}%-18s %-6s %-10s %-9s %-8s %-10s %8s${C_RESET}\n" "Name" "UI" "Type" "Suspend" "Pinned" "State" "RSS(MB)"
	printf "${C_DIM}%s${C_RESET}\n" "$LINE"
	TOTAL=0
	J="/usr/local/modules/_core_/web/assets/modulesdefault.json"
	USERMODULES=$(cat /disk/admin/modules/_config_/_modules_.json 2>/dev/null || echo "{}")
	DNS=$(jq -r '.dns // "none"' /disk/admin/modules/_config_/_core_.json 2>/dev/null)
	for M in $(jq -r 'keys[]' "$J"); do
		if [ -n "$MODULES" ]; then
			case " $MODULES " in
				*" $M "*) ;;
				*) continue ;;
			esac
		fi
		META=$(jq -r --arg m "$M" --argjson u "$USERMODULES" --arg d "$DNS" '
			.[$m] as $mod |
			(if $mod.web == true then "web" else "-" end) + "\t" +
			(if $mod.container then "container" elif ($mod.services // []) != [] then "service" else "-" end) + "\t" +
			(if $mod.suspendNever then "never" elif ($u[$m].noSuspend == true or $m == $d) then "never*" else "idle" end) + "\t" +
			(if $u[$m].noSuspend == true then "yes" else "-" end)
		' "$J")

		OLD_IFS="$IFS"
		IFS='	'
		set -- $META
		IFS="$OLD_IFS"
		WEB="$1"
		TYPE="$2"
		SUSPEND="$3"
		NOSUSPEND="$4"
		[ "$TYPE" = "-" ] && [ "$SUSPEND" != "never" ] && SUSPEND="-"
		if [ "$TYPE" = "container" ]; then
			UNITS="fc-$M"
		else
			UNITS=$(jq -r --arg m "$M" '.[$m].services // [] | .[]' "$J")
		fi
		STATE="-"
		for U in $UNITS; do
			if systemctl -q is-active "$U"; then
				STATE="running"
			else
				STATE="stopped"
				break
			fi
		done
		MB=$(rss $UNITS)
		TOTAL=$((TOTAL + MB))
		[ "$MB" = "0" ] && MB="-"
		if [ "$ACTION" = "list-all" ] || [ "$STATE" = "running" ]; then
			case "$WEB" in
				running) C_STATE="$C_GREEN" ;;
				stopped) C_STATE="$C_DIM" ;;
				*) C_STATE="$C_DIM" ;;
			esac
			case "$TYPE" in
				service) C_TYPE="$C_MAGENTA" ;;
				container) C_TYPE="$C_BLUE" ;;
				*) C_TYPE="$C_DIM" ;;
			esac
			case "$SUSPEND" in
				idle) C_SUSPEND="$C_YELLOW" ;;
				never) C_SUSPEND="$C_BLUE" ;;
				"never*") C_SUSPEND="$C_RED" ;;
				*) C_SUSPEND="$C_DIM" ;;
			esac
			case "$NOSUSPEND" in
				yes) C_PINNED="$C_RED" ;;
				*) C_PINNED="$C_DIM" ;;
			esac
			case "$STATE" in
				running) C_STATE="$C_GREEN" ;;
				stopped) C_STATE="$C_DIM" ;;
				*) C_STATE="$C_DIM" ;;
			esac
			if [ "$MB" -gt 500 ]; then
				C_RSS="$C_RED"
			elif [ "$MB" -gt 100 ]; then
				C_RSS="$C_YELLOW"
			else
				C_RSS="$C_DIM"
			fi
			printf "${C_BOLD}%-18s${C_RESET} ${C_UI}%-6s${C_RESET} ${C_TYPE}%-10s${C_RESET} ${C_SUSPEND}%-9s${C_RESET} ${C_PINNED}%-8s${C_RESET} ${C_STATE}%-10s${C_RESET} ${C_RSS}%8s${C_RESET}\n" "$M" "$WEB" "$TYPE" "$SUSPEND" "$NOSUSPEND" "$STATE" "$MB"
		fi
	done
	printf "${C_DIM}%s${C_RESET}\n" "$LINE"
	printf "${C_BOLD}%-18s %-6s %-10s %-9s %-8s %-10s %8s${C_RESET}\n" "Total" "" "" "" "" "" "$TOTAL"
elif [ "$ACTION" != "nothing" ]; then
	echo "{\"a\":\"$ACTION\"}" | websocat -1 ws://localhost:8094
fi
