#!/bin/sh

set -u

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"

# Snapshot every pane in one tmux call, aggregate with POSIX awk, then apply all
# derived session/window options through one `source-file -` batch. The original
# implementation issued several tmux commands per window, making a single agent
# event take seconds on large servers.
rows=$(tmux_cmd list-panes -a \
    -F '#{session_id}|#{window_id}|#{@agent_inbox_state}|#{@agent_inbox_attention}|#{@agent_inbox_snoozed_until}|#{@agent_inbox_name}' \
    2>/dev/null || true)

[ -n "$rows" ] || exit 0
now=$(now_epoch)

commands=$(printf '%s\n' "$rows" | awk -F '|' -v now="$now" '
    function priority(state) {
        if (state == "blocked") return 4
        if (state == "done") return 3
        if (state == "working") return 2
        if (state == "idle") return 1
        return 0
    }

    {
        session = $1
        window = $2
        state = $3
        attention = $4
        snoozed = $5
        name = $6
        for (field = 7; field <= NF; field++) name = name FS $field

        sessions[session] = 1
        windows[window] = 1
        window_session[window] = session

        if (name == "") next
        if (snoozed ~ /^[0-9]+$/ && snoozed + 0 > now) next
        if (state == "done" && attention == "seen") state = "idle"

        rank = priority(state)
        if (rank == 0) next

        window_count[window]++
        session_count[session]++
        if (rank > window_priority[window]) {
            window_priority[window] = rank
            window_state[window] = state
        }
        if (rank > session_priority[session]) {
            session_priority[session] = rank
            session_state[session] = state
        }
    }

    END {
        for (window in windows) {
            if (window_count[window] > 0) {
                printf "set-option -wq -t %s @agent_inbox_window_state %s\n", window, window_state[window]
                printf "set-option -wq -t %s @agent_inbox_window_count %d\n", window, window_count[window]
            } else {
                printf "set-option -wqu -t %s @agent_inbox_window_state\n", window
                printf "set-option -wqu -t %s @agent_inbox_window_count\n", window
            }
        }

        for (session in sessions) {
            if (session_count[session] > 0) {
                printf "set-option -q -t %s @agent_inbox_session_state %s\n", session, session_state[session]
                printf "set-option -q -t %s @agent_inbox_session_count %d\n", session, session_count[session]
            } else {
                printf "set-option -qu -t %s @agent_inbox_session_state\n", session
                printf "set-option -qu -t %s @agent_inbox_session_count\n", session
            }
        }
    }
')

[ -n "$commands" ] || exit 0
printf '%s\n' "$commands" | tmux_cmd source-file -
