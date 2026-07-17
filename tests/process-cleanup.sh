#!/bin/sh

TEST_NAME='process-cleanup'; export TEST_NAME
. "$(dirname -- "$0")/test-helper.sh"

start_test_server
tmux_test split-window -d -t main:work 'sleep 120'
pane=$(tmux_test list-panes -t main:work -F '#{pane_id}' | head -1)
tmux_test run-shell "$ROOT_DIR/tmux-agent-inbox.tmux"

"$ROOT_DIR/scripts/agent-event.sh" --pane "$pane" working pi
"$ROOT_DIR/scripts/status.sh" >/dev/null
TMUX_AGENT_INBOX_PRINT_DASHBOARD=1 "$ROOT_DIR/scripts/dashboard.sh" >/dev/null
TMUX_AGENT_INBOX_PRINT_FZF=1 "$ROOT_DIR/scripts/dashboard.sh" >/dev/null
TMUX_AGENT_INBOX_NO_COLOR=1 "$ROOT_DIR/scripts/dashboard-preview.sh" pane "$pane" >/dev/null
"$ROOT_DIR/scripts/agent-event.sh" --pane "$pane" "done" pi
TMUX_AGENT_INBOX_PRINT_NEXT=1 "$ROOT_DIR/scripts/next-attention.sh" >/dev/null
TMUX_AGENT_INBOX_SKIP_CONFIG_CHECKS=1 "$ROOT_DIR/scripts/doctor.sh" >/dev/null
"$ROOT_DIR/scripts/agent-event.sh" --pane "$pane" clear

# Allow the one-shot deferred pane hook, if triggered by another test action, to finish.
sleep 0.2
leftovers=$(ps ax -o pid=,command= 2>/dev/null | awk -v root="$ROOT_DIR/scripts/" '
    index($0, root) && $0 !~ /process-cleanup[.]sh/ && $0 !~ /awk -v root/ { print }
')
assert_eq '' "$leftovers" 'plugin commands leave no background process behind'

pass 'plugin command process cleanup'
