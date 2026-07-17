#!/bin/sh

set -u

HOOK_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
EVENT_SCRIPT="$HOOK_DIR/../scripts/agent-event.sh"
event=${1:-}
payload=$(cat 2>/dev/null || true)

# Hooks may also be installed globally and invoked outside tmux.
[ -n "${TMUX_PANE:-}" ] || exit 0

case $event in
    SessionStart)
        "$EVENT_SCRIPT" idle claude
        ;;
    UserPromptSubmit|PreToolUse|PostToolUse|PostToolUseFailure)
        "$EVENT_SCRIPT" working claude
        ;;
    PermissionRequest)
        "$EVENT_SCRIPT" blocked claude 'permission required'
        ;;
    Notification)
        case $payload in
            *permission_prompt*|*elicitation_dialog*)
                "$EVENT_SCRIPT" blocked claude 'input required'
                ;;
            *idle_prompt*)
                "$EVENT_SCRIPT" "done" claude
                ;;
            *)
                "$EVENT_SCRIPT" blocked claude 'input required'
                ;;
        esac
        ;;
    Stop)
        "$EVENT_SCRIPT" "done" claude
        ;;
    SessionEnd)
        "$EVENT_SCRIPT" clear
        ;;
    *)
        exit 0
        ;;
esac
