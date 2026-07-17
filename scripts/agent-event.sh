#!/bin/sh

set -u

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"

target_pane=${TMUX_PANE:-}
if [ "${1:-}" = --pane ]; then
    [ "$#" -ge 2 ] || {
        printf 'agent-event: --pane requires a target\n' >&2
        exit 2
    }
    target_pane=$2
    shift 2
fi

[ "$#" -ge 1 ] || {
    printf 'usage: %s [--pane target] working|blocked|done|idle|seen|clear [agent] [summary]\n' "$0" >&2
    exit 2
}

event=$1
shift

case $event in
    working|blocked|done|idle|seen|clear) ;;
    *)
        printf 'agent-event: unsupported event: %s\n' "$event" >&2
        exit 2
        ;;
esac

[ -n "$target_pane" ] || {
    printf 'agent-event: no target pane; run inside tmux or pass --pane\n' >&2
    exit 1
}

tmux_cmd display-message -p -t "$target_pane" '#{pane_id}' >/dev/null 2>&1 || {
    # Lifecycle hooks can race pane shutdown. Treat a vanished explicit target
    # as a harmless no-op.
    exit 0
}

old_name=$(pane_option "$target_pane" @agent_inbox_name)
old_state=$(pane_option "$target_pane" @agent_inbox_state)
old_attention=$(pane_option "$target_pane" @agent_inbox_attention)
old_summary=$(pane_option "$target_pane" @agent_inbox_summary)

unset_pane_option() {
    tmux_cmd set-option -pqu -t "$target_pane" "$1" 2>/dev/null || true
}

set_pane_option() {
    tmux_cmd set-option -pq -t "$target_pane" "$1" "$2"
}

finish_change() {
    "$SCRIPT_DIR/recompute-rollups.sh"
    tmux_cmd refresh-client -S >/dev/null 2>&1 || true
}

if [ "$event" = clear ]; then
    [ -n "$old_name$old_state$old_attention$old_summary" ] || exit 0
    unset_pane_option @agent_inbox_name
    unset_pane_option @agent_inbox_state
    unset_pane_option @agent_inbox_attention
    unset_pane_option @agent_inbox_changed_at
    unset_pane_option @agent_inbox_summary
    unset_pane_option @agent_inbox_snoozed_until
    finish_change
    exit 0
fi

if [ "$event" = seen ]; then
    # Viewing a completed pane consumes completion attention. A blocked pane
    # remains blocked until its integration reports a real lifecycle change.
    if [ "$old_state" != "done" ] || [ "$old_attention" != unseen ]; then
        exit 0
    fi
    new_name=$old_name
    new_state=idle
    new_attention=seen
    new_summary=''
else
    supplied_name=${1:-}
    if [ "$#" -gt 0 ]; then
        shift
    fi
    supplied_summary=$*

    if [ -n "$supplied_name" ]; then
        new_name=$supplied_name
    elif [ -n "$old_name" ]; then
        new_name=$old_name
    else
        new_name=agent
    fi

    new_summary=$supplied_summary
    case $event in
        working)
            new_state=working
            new_attention=seen
            ;;
        blocked)
            new_state=blocked
            new_attention=unseen
            ;;
        done)
            visible_done=$(global_option @agent-inbox-mark-visible-done-seen on)
            visibility=$(tmux_cmd display-message -p -t "$target_pane" \
                '#{pane_active}|#{window_active}|#{session_attached}' 2>/dev/null || true)
            case $visibility in
                1\|1\|[1-9]*) pane_visible=yes ;;
                *) pane_visible=no ;;
            esac

            if [ "$visible_done" = on ] && [ "$pane_visible" = yes ]; then
                new_state=idle
                new_attention=seen
            else
                new_state="done"
                new_attention=unseen
            fi
            ;;
        idle)
            new_state=idle
            new_attention=seen
            ;;
    esac
fi

should_notify=no
case $new_state:$new_attention in
    blocked:unseen|done:unseen)
        if [ "$new_state" != "$old_state" ] || [ "$old_attention" != unseen ]; then
            should_notify=yes
        fi
        ;;
esac

if [ "$new_name" = "$old_name" ] && \
   [ "$new_state" = "$old_state" ] && \
   [ "$new_attention" = "$old_attention" ] && \
   [ "$new_summary" = "$old_summary" ]; then
    exit 0
fi

set_pane_option @agent_inbox_name "$new_name"
set_pane_option @agent_inbox_state "$new_state"
set_pane_option @agent_inbox_attention "$new_attention"
set_pane_option @agent_inbox_changed_at "$(now_epoch)"
if [ -n "$new_summary" ]; then
    set_pane_option @agent_inbox_summary "$new_summary"
else
    unset_pane_option @agent_inbox_summary
fi

finish_change
if [ "$should_notify" = yes ]; then
    "$SCRIPT_DIR/notify.sh" "$new_state" "$target_pane" "$new_name" "$new_summary" \
        >/dev/null 2>&1 || true
fi
