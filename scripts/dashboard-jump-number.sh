#!/bin/sh

set -u

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"

number=${1:-}
shortcut_file=${TMUX_AGENT_INBOX_SHORTCUT_FILE:-}
case $number in
    [1-9]) ;;
    *) exit 0 ;;
esac
[ -n "$shortcut_file" ] && [ -f "$shortcut_file" ] || exit 0

tab=$(printf '\t')
target=$(awk -F "$tab" -v number="$number" -v separator="$tab" '$1 == number { print $2 separator $3; exit }' "$shortcut_file")
[ -n "$target" ] || exit 0

pane_id=${target%%${tab}*}
session_id=${target#*${tab}}
[ -n "$pane_id" ] && [ -n "$session_id" ] || exit 0

tmux_cmd select-window -t "$pane_id" 2>/dev/null || exit 0
tmux_cmd select-pane -t "$pane_id" 2>/dev/null || exit 0
tmux_cmd switch-client -t "$session_id" 2>/dev/null || exit 0
"$SCRIPT_DIR/mark-seen.sh" "$pane_id"
