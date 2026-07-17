#!/bin/sh

set -eu

BENCH_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
ROOT_DIR=$(CDPATH='' cd -- "$BENCH_DIR/.." && pwd)
REPEATS=${REPEATS:-3}
SIZES=${SIZES:-"10 50 100"}
SOCKET="agent-inbox-benchmark-$$"
export TMUX_AGENT_INBOX_SOCKET=$SOCKET

cleanup() {
    tmux -L "$SOCKET" kill-server >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM HUP

create_layout() {
    pane_count=$1
    cleanup

    created=0
    session_index=0
    while [ "$created" -lt "$pane_count" ]; do
        session="bench-$session_index"
        tmux -L "$SOCKET" -f /dev/null new-session -d -s "$session" -n w0 'sleep 300'
        created=$((created + 1))
        window_index=1
        while [ "$window_index" -lt 10 ] && [ "$created" -lt "$pane_count" ]; do
            tmux -L "$SOCKET" new-window -d -t "$session:" -n "w$window_index" 'sleep 300'
            created=$((created + 1))
            window_index=$((window_index + 1))
        done
        session_index=$((session_index + 1))
    done

    index=0
    panes=$(tmux -L "$SOCKET" list-panes -a -F '#{pane_id}')
    while IFS= read -r pane; do
        [ -n "$pane" ] || continue
        case $((index % 4)) in
            0) state=blocked; attention=unseen ;;
            1) state="done"; attention=unseen ;;
            2) state=working; attention=seen ;;
            *) state=idle; attention=seen ;;
        esac
        tmux -L "$SOCKET" set-option -pq -t "$pane" @agent_inbox_name benchmark \
            \; set-option -pq -t "$pane" @agent_inbox_state "$state" \
            \; set-option -pq -t "$pane" @agent_inbox_attention "$attention"
        index=$((index + 1))
    done <<EOF
$panes
EOF
}

measure_once() {
    timing=$(
        { /usr/bin/time -p env TMUX_AGENT_INBOX_SOCKET="$SOCKET" \
            "$ROOT_DIR/scripts/recompute-rollups.sh" >/dev/null; } 2>&1
    )
    printf '%s\n' "$timing" | awk '$1 == "real" { print $2; exit }'
}

is_positive_integer() {
    case $1 in ''|*[!0-9]*) return 1 ;; *) return 0 ;; esac
}

is_positive_integer "$REPEATS" && [ "$REPEATS" -gt 0 ] || {
    printf 'REPEATS must be a positive integer\n' >&2
    exit 2
}

printf 'Roll-up recomputation benchmark\n'
printf 'tmux: %s\n' "$(tmux -V)"
printf 'repeats: %s\n\n' "$REPEATS"
printf '%-8s %-10s %-10s\n' panes average_s max_s

for size in $SIZES; do
    is_positive_integer "$size" || {
        printf 'invalid pane count: %s\n' "$size" >&2
        exit 2
    }
    create_layout "$size"

    samples=''
    repeat=0
    while [ "$repeat" -lt "$REPEATS" ]; do
        sample=$(measure_once)
        samples="${samples}${sample}\n"
        repeat=$((repeat + 1))
    done

    stats=$(printf '%b' "$samples" | awk '
        NF { sum += $1; if ($1 > max) max = $1; count++ }
        END { if (count) printf "%.3f %.3f", sum / count, max }
    ')
    average=${stats%% *}
    maximum=${stats#* }
    printf '%-8s %-10s %-10s\n' "$size" "$average" "$maximum"
done
