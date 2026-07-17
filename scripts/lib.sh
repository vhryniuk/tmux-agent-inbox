#!/bin/sh

# Shared helpers. This file is sourced by plugin scripts.

TMUX_BIN=${TMUX_BIN:-tmux}

tmux_cmd() {
    if [ -n "${TMUX_AGENT_INBOX_SOCKET:-}" ]; then
        command "$TMUX_BIN" -L "$TMUX_AGENT_INBOX_SOCKET" "$@"
    else
        command "$TMUX_BIN" "$@"
    fi
}

global_option() {
    option_name=$1
    default_value=$2

    if tmux_cmd show-option -g "$option_name" >/dev/null 2>&1; then
        tmux_cmd show-option -gqv "$option_name"
    else
        printf '%s\n' "$default_value"
    fi
}

notification_channels() {
    notify_mode=${1:-off}
    client_flags=${2:-}

    case $notify_mode in
        bell) printf '%s\n' 'bell' ;;
        desktop) printf '%s\n' 'desktop' ;;
        both) printf '%s\n' 'bell desktop' ;;
        smart)
            case ,$client_flags, in
                *,focused,*) printf '%s\n' 'bell' ;;
                *) printf '%s\n' 'desktop' ;;
            esac
            ;;
    esac
}

pane_option() {
    target_pane=$1
    option_name=$2
    tmux_cmd show-option -pqv -t "$target_pane" "$option_name" 2>/dev/null || true
}

now_epoch() {
    date +%s
}

is_positive_integer() {
    case ${1:-} in
        ''|*[!0-9]*) return 1 ;;
        *) return 0 ;;
    esac
}
