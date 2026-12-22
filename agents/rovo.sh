# shellcheck shell=bash
# Rovo CLI (https://community.atlassian.com/forums/discussion/3315222/introducing-rovo-cli-beta)
#
# Rovo writes one directory per conversation, without a process id. Only pick a session when
# one process works in the directory and exactly one conversation there changed since it started.

# shellcheck disable=SC2034 # read by keep_flags (scripts/lib.sh)
rovo_value_flags="--model --config-override"
rovo_optional_flags="--restore --resume"
rovo_drop_flags="--restore --resume"

rovo_match() {
	proc_argv "$1" || return 1
	# The standalone launcher may show up as its bundled binary, also used by other CLIs.
	case ${ARGV[0]} in rovo | */rovo | */rovo/*/atlassian_cli_rovodev) ;; *) return 1 ;; esac
	set -- "${ARGV[@]:1}"
	[[ ${1:-} == run ]] && shift
	# A positional message is a one-shot request. Don't start it again or replay arbitrary flags.
	local override=""
	while (( $# )); do
		case $1 in
		--model) shift 2 || return 1 ;;
		--config-override) [[ -z $override ]] || return 1; override=1; shift 2 || return 1 ;;
		--restore | --resume) shift; [[ -z ${1:-} || $1 == -* ]] || shift ;;
		--model=* | --restore=* | --resume=* | --verbose | --no-verbose) shift ;;
		*) return 1 ;;
		esac
	done
}

rovo_session() {
	local cwd since dir="$HOME/.rovo/sessions" config f id m
	alone_in_cwd "$1" rovo_match && cwd=$(proc_cwd "$1") && since=$(proc_start_epoch "$1") && proc_args "$1" || return 1
	# Only accept a directory override, never copy arbitrary configuration into a restore command.
	if config=$(flag_value --config-override "${ARGV[@]}"); then
		dir=$(jq -er 'select(keys == ["sessions"] and (.sessions | keys) == ["persistenceDir"]) |
			.sessions.persistenceDir | select(startswith("/"))' <<< "$config") || return 1
	fi
	for f in "$dir"/*/session_context.json; do
		[[ -f $f ]] && m=$(file_mtime "$f") && ((m >= since)) || continue
		id=${f%/*}
		id=${id##*/}
		[[ $id =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]] || continue
		jq -e --arg cwd "$cwd" '.workspace_path == $cwd' "${f%/*}/metadata.json" > /dev/null && printf '%s\n' "$id"
	done | unique_line
}

rovo_resume() {
	local mode=""
	proc_args "$1" || return 1
	[[ ${ARGV[0]:-} == run ]] && mode=" run"
	printf 'rovo%s --restore %s%s' "$mode" "$2" "$(keep_flags rovo "${ARGV[@]}")"
}
