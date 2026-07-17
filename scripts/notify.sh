#!/bin/sh

set -u

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"

state=${1:-}
target_pane=${2:-}
agent_name=${3:-agent}
summary=${4:-}

notify_mode=$(global_option @agent-inbox-notify off)
case $notify_mode in
    off|'') exit 0 ;;
    bell|desktop|both|smart) ;;
    *) exit 0 ;;
esac

case $state in
    blocked)
        action='needs attention'
        notification_title='Agent needs attention'
        ;;
    done)
        action='finished'
        notification_title='Agent finished'
        ;;
    *) exit 0 ;;
esac

clean_text() {
    printf '%s' "$1" | awk '
        {
            gsub(/[[:cntrl:]]/, " ")
            printf "%s%s", separator, $0
            separator = " "
        }
    '
}

agent_name=$(clean_text "$agent_name")
summary=$(clean_text "$summary")
location=$(tmux_cmd display-message -p -t "$target_pane" \
    '#{session_name}:#{window_index}.#{pane_index}' 2>/dev/null || true)
location=$(clean_text "$location")

message="${agent_name:-agent} $action"
[ -n "$summary" ] && message="$message: $summary"
[ -n "$location" ] && message="$message ($location)"

# Test-only event sink. It also verifies that repeated lifecycle events do not
# emit repeated notifications without requiring an attached terminal client.
if [ -n "${TMUX_AGENT_INBOX_NOTIFY_LOG:-}" ]; then
    printf '%s\t%s\t%s\n' "$state" "$target_pane" "$message" >>"$TMUX_AGENT_INBOX_NOTIFY_LOG"
fi

clients=$(tmux_cmd list-clients -F '#{client_tty} #{client_flags}' 2>/dev/null || true)
[ -n "$clients" ] || exit 0

while read -r client_tty client_flags; do
    [ -n "$client_tty" ] || continue
    channels=$(notification_channels "$notify_mode" "$client_flags")

    case " $channels " in
        *' bell '*)
            if [ -c "$client_tty" ] && [ -w "$client_tty" ]; then
                # Write BEL directly to the attached client terminal. The terminal
                # decides whether this is a sound, visual flash, or dock bounce.
                printf '\a' >"$client_tty" 2>/dev/null || true
            fi
            ;;
    esac

    case " $channels " in
        *' desktop '*)
            if [ -c "$client_tty" ] && [ -w "$client_tty" ]; then
                # OSC 777 is supported by Ghostty and several other terminals. Control
                # characters were removed above; semicolons are replaced because they
                # delimit the protocol title and body fields.
                desktop_message=$(printf '%s' "$message" | tr ';' ' ')
                printf '\033]777;notify;%s;%s\033\\' \
                    "$notification_title" "$desktop_message" >"$client_tty" 2>/dev/null || true
            fi
            ;;
    esac
done <<EOF
$clients
EOF

exit 0
