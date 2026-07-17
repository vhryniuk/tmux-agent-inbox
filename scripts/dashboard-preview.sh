#!/bin/sh

set -u

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"

kind=${1:-}
target=${2:-}
status_session=${3:-}
separator=$(printf '\034')
ascii=$(global_option @agent-inbox-ascii on)
no_color=${TMUX_AGENT_INBOX_NO_COLOR:-0}

case $kind in
    empty)
        printf 'No tracked agents.\n\nPress s to create and open a new tmux session.\n'
        exit 0
        ;;
    session|window|pane) ;;
    status)
        case $target in blocked|done|working|idle) ;; *) printf 'Unknown dashboard item\n'; exit 0 ;; esac
        case $status_session in '$'[0-9]*) ;; *) printf 'Unknown dashboard item\n'; exit 0 ;; esac
        ;;
    *) printf 'Unknown dashboard item\n'; exit 0 ;;
esac
[ -n "$target" ] || exit 0

if [ "$no_color" = 1 ]; then
    bold=''
    dim=''
    red=''
    green=''
    blue=''
    reset=''
else
    escape=$(printf '\033')
    bold="${escape}[1m"
    dim="${escape}[2m"
    red="${escape}[1;31m"
    green="${escape}[1;32m"
    blue="${escape}[1;34m"
    reset="${escape}[0m"
fi

set_state_display() {
    state=$1
    attention=${2:-seen}
    if [ "$state" = "done" ] && [ "$attention" = seen ]; then
        state=idle
    fi
    case $state in
        blocked)
            rank=4; badge=BLOCKED; state_colour=$red; state_symbol='!'
            ;;
        done)
            rank=3; badge=DONE; state_colour=$green
            if [ "$ascii" = off ]; then state_symbol='✓'; else state_symbol='+'; fi
            ;;
        working)
            rank=2; badge=RUNNING; state_colour=$blue
            if [ "$ascii" = off ]; then state_symbol='●'; else state_symbol='*'; fi
            ;;
        *)
            rank=1; badge=IDLE; state_colour=$dim
            if [ "$ascii" = off ]; then state_symbol='·'; else state_symbol='-'; fi
            ;;
    esac
}

print_rule() {
    width=${FZF_PREVIEW_COLUMNS:-64}
    case $width in ''|*[!0-9]*) width=64 ;; esac
    [ "$width" -gt 78 ] && width=78
    [ "$width" -lt 20 ] && width=20
    awk -v width="$width" 'BEGIN { for (i = 0; i < width; i++) printf "-"; printf "\n" }'
}

format_age() {
    changed_at=$1
    case $changed_at in
        ''|*[!0-9]*) printf 'unknown'; return ;;
    esac
    age=$(( $(now_epoch) - changed_at ))
    [ "$age" -lt 0 ] && age=0
    if [ "$age" -lt 60 ]; then
        printf '%ss ago' "$age"
    elif [ "$age" -lt 3600 ]; then
        printf '%sm ago' $((age / 60))
    elif [ "$age" -lt 86400 ]; then
        printf '%sh ago' $((age / 3600))
    else
        printf '%sd ago' $((age / 86400))
    fi
}

if [ "$kind" = pane ]; then
    metadata=$(tmux_cmd display-message -p -t "$target" "#{session_name}${separator}#{window_index}${separator}#{window_name}${separator}#{pane_index}${separator}#{@agent_inbox_name}${separator}#{@agent_inbox_state}${separator}#{@agent_inbox_attention}${separator}#{@agent_inbox_summary}${separator}#{@agent_inbox_changed_at}" 2>/dev/null || true)
    [ -n "$metadata" ] || { printf 'Pane is no longer available.\n'; exit 0; }

    old_ifs=$IFS
    IFS=$separator
    # Intentional field splitting on the private separator.
    # shellcheck disable=SC2086
    set -- $metadata
    IFS=$old_ifs
    session_name=${1:-}
    window_index=${2:-}
    window_name=${3:-}
    pane_index=${4:-}
    agent_name=${5:-agent}
    pane_state=${6:-idle}
    attention=${7:-seen}
    summary=${8:-}
    changed_at=${9:-}

    set_state_display "$pane_state" "$attention"
    printf '%s%s %s%s\n' "$state_colour" "$state_symbol" "$badge" "$reset"
    printf '%s%s%s\n' "$bold" "$agent_name" "$reset"
    printf '%s%s · %s:%s · pane %s%s\n' "$dim" "$session_name" "$window_index" "$window_name" "$pane_index" "$reset"
    [ -n "$summary" ] && printf '\n%s\n' "$summary"
    printf '\n%sChanged %s%s\n' "$dim" "$(format_age "$changed_at")" "$reset"
    print_rule
    tmux_cmd capture-pane -ep -t "$target" -S -100 2>/dev/null || printf 'Pane preview unavailable.\n'
    exit 0
fi

filter_state=
case $kind in
    session)
        scope_name=$(tmux_cmd display-message -p -t "$target" '#{session_name}' 2>/dev/null || true)
        rows=$(tmux_cmd list-panes -s -t "$target" -F "#{window_index}${separator}#{window_name}${separator}#{pane_index}${separator}#{pane_id}${separator}#{@agent_inbox_state}${separator}#{@agent_inbox_attention}${separator}#{@agent_inbox_snoozed_until}${separator}#{@agent_inbox_name}${separator}#{@agent_inbox_summary}" 2>/dev/null || true)
        scope_label=SESSION
        ;;
    window)
        scope_name=$(tmux_cmd display-message -p -t "$target" '#{window_index}:#{window_name}' 2>/dev/null || true)
        rows=$(tmux_cmd list-panes -t "$target" -F "#{window_index}${separator}#{window_name}${separator}#{pane_index}${separator}#{pane_id}${separator}#{@agent_inbox_state}${separator}#{@agent_inbox_attention}${separator}#{@agent_inbox_snoozed_until}${separator}#{@agent_inbox_name}${separator}#{@agent_inbox_summary}" 2>/dev/null || true)
        scope_label=WINDOW
        ;;
    status)
        filter_state=$target
        scope_name=$(tmux_cmd display-message -p -t "$status_session" '#{session_name}' 2>/dev/null || true)
        rows=$(tmux_cmd list-panes -s -t "$status_session" -F "#{window_index}${separator}#{window_name}${separator}#{pane_index}${separator}#{pane_id}${separator}#{@agent_inbox_state}${separator}#{@agent_inbox_attention}${separator}#{@agent_inbox_snoozed_until}${separator}#{@agent_inbox_name}${separator}#{@agent_inbox_summary}" 2>/dev/null || true)
        scope_label='PROJECT STATUS'
        ;;
esac

now=$(now_epoch)
count=0
highest_rank=0
highest_badge=IDLE
while IFS=$separator read -r _window_index _window_name _pane_index _pane_id pane_state attention snoozed_until agent_name _summary; do
    [ -n "$agent_name" ] || continue
    case $snoozed_until in
        ''|*[!0-9]*) ;;
        *) [ "$snoozed_until" -gt "$now" ] && continue ;;
    esac
    set_state_display "$pane_state" "$attention"
    [ -n "$filter_state" ] && [ "$state" != "$filter_state" ] && continue
    count=$((count + 1))
    case $badge in
        BLOCKED) blocked_count=$(( ${blocked_count:-0} + 1 )) ;;
        DONE) done_count=$(( ${done_count:-0} + 1 )) ;;
        RUNNING) running_count=$(( ${running_count:-0} + 1 )) ;;
        IDLE) idle_count=$(( ${idle_count:-0} + 1 )) ;;
    esac
    if [ "$rank" -gt "$highest_rank" ]; then
        highest_rank=$rank
        highest_badge=$badge
        highest_colour=$state_colour
        highest_symbol=$state_symbol
    fi
done <<EOF
$rows
EOF

noun=agents
[ "$count" -eq 1 ] && noun=agent
printf '%s%s%s\n' "$dim" "$scope_label" "$reset"
printf '%s%s%s\n' "$bold" "$scope_name" "$reset"
if [ "$count" -gt 0 ]; then
    case $highest_badge in
        BLOCKED) headline='NEEDS ATTENTION' ;;
        DONE) headline='COMPLETED · UNSEEN' ;;
        RUNNING) headline='IN PROGRESS' ;;
        *) headline='ALL IDLE' ;;
    esac
    printf '%s%s %s%s%s · %d %s\n' "$highest_colour" "$highest_symbol" "$bold" "$headline" "$reset" "$count" "$noun"
fi
print_rule
if [ "$count" -eq 0 ]; then
    printf 'No tracked agents in this scope.\n'
    exit 0
fi

print_agent_group() {
    wanted_badge=$1
    group_count=$2
    [ "$group_count" -gt 0 ] || return 0
    printf '\n%s%s · %d%s\n' "$bold" "$wanted_badge" "$group_count" "$reset"
    while IFS=$separator read -r window_index window_name pane_index pane_id pane_state attention snoozed_until agent_name summary; do
        [ -n "$agent_name" ] || continue
        case $snoozed_until in
            ''|*[!0-9]*) ;;
            *) [ "$snoozed_until" -gt "$now" ] && continue ;;
        esac
        set_state_display "$pane_state" "$attention"
        [ -n "$filter_state" ] && [ "$state" != "$filter_state" ] && continue
        [ "$badge" = "$wanted_badge" ] || continue
        printf '  %s%s%s %-12s  %s%s:%s · %s%s' "$state_colour" "$state_symbol" "$reset" "$agent_name" "$dim" "$window_index" "$window_name" "$pane_index" "$reset"
        [ -n "$summary" ] && printf '  - %s' "$summary"
        printf '\n'
    done <<EOF
$rows
EOF
}

print_agent_group BLOCKED "${blocked_count:-0}"
print_agent_group DONE "${done_count:-0}"
print_agent_group RUNNING "${running_count:-0}"
print_agent_group IDLE "${idle_count:-0}"
