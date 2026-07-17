#!/bin/sh

set -u

HOOK_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
EVENT_SCRIPT="$HOOK_DIR/../scripts/agent-event.sh"
event=${1:-}

# Drain the hook payload without requiring a JSON parser.
cat >/dev/null 2>&1 || true

[ -n "${TMUX_PANE:-}" ] || exit 0

case $event in
    SessionStart)
        "$EVENT_SCRIPT" idle codex
        ;;
    UserPromptSubmit|PreToolUse|PostToolUse)
        "$EVENT_SCRIPT" working codex
        ;;
    PermissionRequest|Notification)
        "$EVENT_SCRIPT" blocked codex 'input required'
        ;;
    Stop)
        "$EVENT_SCRIPT" "done" codex
        ;;
    SessionEnd)
        "$EVENT_SCRIPT" clear
        ;;
    *)
        exit 0
        ;;
esac
