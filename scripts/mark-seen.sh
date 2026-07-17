#!/bin/sh

set -u

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"

target_pane=${1:-${TMUX_PANE:-}}
[ -n "$target_pane" ] || exit 0

tmux_cmd display-message -p -t "$target_pane" '#{pane_id}' >/dev/null 2>&1 || exit 0

state=$(pane_option "$target_pane" @agent_inbox_state)
attention=$(pane_option "$target_pane" @agent_inbox_attention)

if [ "$state" = "done" ] && [ "$attention" = unseen ]; then
    "$SCRIPT_DIR/agent-event.sh" --pane "$target_pane" seen >/dev/null 2>&1 || true
fi
