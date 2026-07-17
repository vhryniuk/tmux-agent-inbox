#!/bin/sh

set -u

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"

now=$(now_epoch)
rows=$(tmux_cmd list-panes -a \
    -F '#{session_id}|#{window_index}|#{pane_index}|#{pane_id}|#{@agent_inbox_state}|#{@agent_inbox_attention}|#{@agent_inbox_snoozed_until}|#{@agent_inbox_name}' \
    2>/dev/null || true)

find_target() {
    wanted=$1
    while IFS='|' read -r session_id _window_index _pane_index pane_id state attention snoozed_until agent_name; do
        [ -n "$agent_name" ] || continue

        if is_positive_integer "$snoozed_until" && [ "$snoozed_until" -gt "$now" ]; then
            continue
        fi

        case $wanted in
            blocked)
                [ "$state" = blocked ] || continue
                ;;
            done)
                [ "$state" = "done" ] && [ "$attention" = unseen ] || continue
                ;;
        esac

        printf '%s|%s\n' "$session_id" "$pane_id"
        return 0
    done <<EOF
$rows
EOF
    return 1
}

target=$(find_target blocked || true)
[ -n "$target" ] || target=$(find_target "done" || true)

if [ -z "$target" ]; then
    tmux_cmd display-message 'agent inbox: nothing needs attention'
    exit 0
fi

session_id=${target%%|*}
pane_id=${target#*|}

if [ "${TMUX_AGENT_INBOX_PRINT_NEXT:-}" = 1 ]; then
    printf '%s\n' "$pane_id"
    exit 0
fi

# Select the target inside its session before moving the invoking client.
tmux_cmd select-window -t "$pane_id"
tmux_cmd select-pane -t "$pane_id"
tmux_cmd switch-client -t "$session_id"

# A completed item is consumed by navigation; blocked remains blocked.
"$SCRIPT_DIR/mark-seen.sh" "$pane_id"
