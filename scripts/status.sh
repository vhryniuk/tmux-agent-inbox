#!/bin/sh

set -u

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"

ascii=$(global_option @agent-inbox-ascii on)
status_style=$(global_option @agent-inbox-status-style badges)
now=$(now_epoch)
blocked=0
done_count=0
working=0

rows=$(tmux_cmd list-panes -a \
    -F '#{@agent_inbox_name}|#{@agent_inbox_state}|#{@agent_inbox_attention}|#{@agent_inbox_snoozed_until}' \
    2>/dev/null || true)

while IFS='|' read -r agent_name state attention snoozed_until; do
    [ -n "$agent_name" ] || continue

    if is_positive_integer "$snoozed_until" && [ "$snoozed_until" -gt "$now" ]; then
        continue
    fi

    case $state in
        blocked) blocked=$((blocked + 1)) ;;
        done)
            [ "$attention" = unseen ] && done_count=$((done_count + 1))
            ;;
        working) working=$((working + 1)) ;;
    esac
done <<EOF
$rows
EOF

[ $((blocked + done_count + working)) -gt 0 ] || exit 0

if [ "$ascii" = off ]; then
    blocked_icon='?'
    done_icon='✓'
    working_icon='●'
else
    blocked_icon='!'
    done_icon='+'
    working_icon='*'
fi

case $status_style in
    plain)
        printf 'agents'
        [ "$blocked" -gt 0 ] && printf ' #[fg=colour203,bold]%s%d#[default]' "$blocked_icon" "$blocked"
        [ "$done_count" -gt 0 ] && printf ' #[fg=colour114,bold]%s%d#[default]' "$done_icon" "$done_count"
        [ "$working" -gt 0 ] && printf ' #[fg=colour220]%s%d#[default]' "$working_icon" "$working"
        ;;
    *)
        # Keep the whole agent summary in one visual container. State is
        # communicated by foreground colour rather than unrelated tiles.
        printf '#[fg=#9aa8a1,bg=#111713,none] agents'
        [ "$blocked" -gt 0 ] && printf '#[fg=#ff7b72,bg=#111713,bold]  %s %d' "$blocked_icon" "$blocked"
        [ "$done_count" -gt 0 ] && printf '#[fg=#7ee787,bg=#111713,bold]  %s %d' "$done_icon" "$done_count"
        [ "$working" -gt 0 ] && printf '#[fg=#79c0ff,bg=#111713,bold]  %s %d' "$working_icon" "$working"
        printf '#[fg=#9aa8a1,bg=#111713,none] #[default]'
        ;;
esac

# A false final test must not become the script's exit status. Tmux displays
# command output even when a status command exits non-zero, but integrations and
# diagnostics should be able to treat every valid rendered state as success.
exit 0
