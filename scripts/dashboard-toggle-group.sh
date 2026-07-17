#!/bin/sh

set -u

kind=${1:-}
target=${2:-}
session_id=${3:-}
state_file=${TMUX_AGENT_INBOX_COLLAPSED_FILE:-}

case $kind in
    status)
        case $target in blocked|done|working|idle) ;; *) exit 0 ;; esac
        case $session_id in '$'[0-9]*) ;; *) exit 0 ;; esac
        collapse_target="${session_id}:${target}"
        ;;
    session)
        case $target in '$'[0-9]*) ;; *) exit 0 ;; esac
        collapse_target=$target
        ;;
    *) exit 0 ;;
esac
[ -n "$state_file" ] || exit 0

state_dir=${state_file%/*}
[ "$state_dir" != "$state_file" ] || state_dir=.
[ -d "$state_dir" ] || exit 0
[ -f "$state_file" ] || : >"$state_file"

temporary_file="${state_file}.tmp.$$"
cleanup() {
    rm -f "$temporary_file"
}
trap cleanup EXIT HUP INT TERM

if grep -Fqx "$collapse_target" "$state_file" 2>/dev/null; then
    grep -Fvx "$collapse_target" "$state_file" >"$temporary_file" || true
else
    cat "$state_file" >"$temporary_file"
    printf '%s\n' "$collapse_target" >>"$temporary_file"
fi

mv "$temporary_file" "$state_file"
