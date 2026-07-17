#!/bin/sh

# Inspired by tmux-agent-status.

CURRENT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
TMUX_BIN=${TMUX_BIN:-tmux}

get_option() {
    option_name=$1
    default_value=$2
    if "$TMUX_BIN" show-option -g "$option_name" >/dev/null 2>&1; then
        "$TMUX_BIN" show-option -gqv "$option_name"
    else
        printf '%s\n' "$default_value"
    fi
}

dashboard_key=$(get_option @agent-inbox-dashboard-key o)
next_key=$(get_option @agent-inbox-next-key n)
status_enabled=$(get_option @agent-inbox-status on)

if [ -n "$dashboard_key" ]; then
    "$TMUX_BIN" bind-key "$dashboard_key" run-shell "$CURRENT_DIR/scripts/dashboard.sh"
fi
if [ -n "$next_key" ]; then
    "$TMUX_BIN" bind-key "$next_key" run-shell "$CURRENT_DIR/scripts/next-attention.sh"
fi

mark_seen="$CURRENT_DIR/scripts/mark-seen.sh"
recompute="$CURRENT_DIR/scripts/recompute-rollups.sh"

# Stable hook array indexes make repeated plugin loading idempotent.
"$TMUX_BIN" set-hook -g 'after-select-pane[200]' "run-shell -b '$mark_seen \"#{pane_id}\"'"
"$TMUX_BIN" set-hook -g 'after-select-window[200]' "run-shell -b '$mark_seen \"#{pane_id}\"'"
"$TMUX_BIN" set-hook -g 'client-session-changed[200]' "run-shell -b '$mark_seen \"#{pane_id}\"'"
# Pane removal can race with a batched roll-up snapshot, and refresh-client may
# lose its client while an entire session is closing. Hook cleanup is best
# effort; normal lifecycle commands still report real recomputation failures.
"$TMUX_BIN" set-hook -g 'after-kill-pane[200]' "run-shell -b '$recompute >/dev/null 2>&1 && $TMUX_BIN refresh-client -S >/dev/null 2>&1 || true'"
# pane-exited fires before tmux has always removed the pane. Defer this one-shot
# cleanup briefly so natural process exits cannot leave stale parent roll-ups.
"$TMUX_BIN" set-hook -g 'pane-exited[200]' "run-shell -b 'sleep 0.05 && $recompute >/dev/null 2>&1 && $TMUX_BIN refresh-client -S >/dev/null 2>&1 || true'"

if [ "$status_enabled" = on ]; then
    status_command="#($CURRENT_DIR/scripts/status.sh)"
    current_status_right=$("$TMUX_BIN" show-option -gqv status-right)
    case $current_status_right in
        *tmux-agent-inbox/scripts/status.sh*) ;;
        *) "$TMUX_BIN" set-option -ag status-right " $status_command" ;;
    esac
fi

# Seed roll-ups for panes that were populated before a config reload.
"$recompute" >/dev/null 2>&1 || true
