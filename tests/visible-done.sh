#!/bin/sh

TEST_NAME='visible-done'; export TEST_NAME
. "$(dirname -- "$0")/test-helper.sh"

start_test_server
pane=$(tmux_test display-message -p -t main:work '#{pane_id}')
tmp_dir=$(mktemp -d)
fifo="$tmp_dir/control-in"
control_pid=''

cleanup_visible_test() {
    if [ -n "$control_pid" ]; then
        kill "$control_pid" >/dev/null 2>&1 || true
    fi
    rm -rf "$tmp_dir"
    cleanup_test_server
}
trap cleanup_visible_test EXIT INT TERM HUP

mkfifo "$fifo"
tmux -L "$TEST_SOCKET" -C attach-session -t main <"$fifo" >"$tmp_dir/control-out" 2>"$tmp_dir/control-err" &
control_pid=$!
exec 3>"$fifo"

tries=0
while [ "$(tmux_test display-message -p -t "$pane" '#{session_attached}')" -eq 0 ] && [ "$tries" -lt 20 ]; do
    sleep 0.05
    tries=$((tries + 1))
done

"$ROOT_DIR/scripts/agent-event.sh" --pane "$pane" "done" claude
assert_eq idle "$(pane_opt "$pane" @agent_inbox_state)" 'visible completion is immediately idle by default'
assert_eq seen "$(pane_opt "$pane" @agent_inbox_attention)" 'visible completion is immediately seen by default'

tmux_test set-option -g @agent-inbox-mark-visible-done-seen off
"$ROOT_DIR/scripts/agent-event.sh" --pane "$pane" working claude
"$ROOT_DIR/scripts/agent-event.sh" --pane "$pane" "done" claude
assert_eq "done" "$(pane_opt "$pane" @agent_inbox_state)" 'visible completion can be configured as unseen'
assert_eq unseen "$(pane_opt "$pane" @agent_inbox_attention)" 'configured visible completion enters inbox'

pass 'visible completion policy'
