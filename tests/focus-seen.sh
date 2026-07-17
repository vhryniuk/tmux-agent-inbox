#!/bin/sh

TEST_NAME='focus-seen'; export TEST_NAME
. "$(dirname -- "$0")/test-helper.sh"

start_test_server
tmux_test split-window -d -t main:work 'sleep 120'
panes=$(tmux_test list-panes -t main:work -F '#{pane_id}')
p1=$(printf '%s\n' "$panes" | head -1)
p2=$(printf '%s\n' "$panes" | tail -1)

# Load through tmux so the plugin inherits the isolated socket.
tmux_test run-shell "$ROOT_DIR/tmux-agent-inbox.tmux"
"$ROOT_DIR/scripts/agent-event.sh" --pane "$p2" "done" claude
assert_eq "done" "$(pane_opt "$p2" @agent_inbox_state)" 'detached completion starts done'

tmux_test select-pane -t "$p1"
tmux_test select-pane -t "$p2"
tries=0
while [ "$(pane_opt "$p2" @agent_inbox_state)" != idle ] && [ "$tries" -lt 20 ]; do
    sleep 0.05
    tries=$((tries + 1))
done
assert_eq idle "$(pane_opt "$p2" @agent_inbox_state)" 'focus hook marks completion seen'

"$ROOT_DIR/scripts/agent-event.sh" --pane "$p1" blocked codex
tmux_test select-pane -t "$p1"
sleep 0.1
assert_eq blocked "$(pane_opt "$p1" @agent_inbox_state)" 'focus hook leaves blocked state intact'

window_id=$(tmux_test display-message -p -t "$p1" '#{window_id}')
assert_eq 2 "$(tmux_test show-option -wqv -t "$window_id" @agent_inbox_window_count)" 'both tracked panes contribute before exit'
tmux_test kill-pane -t "$p2"
tries=0
while [ "$(tmux_test show-option -wqv -t "$window_id" @agent_inbox_window_count)" != 1 ] && [ "$tries" -lt 20 ]; do
    sleep 0.05
    tries=$((tries + 1))
done
assert_eq 1 "$(tmux_test show-option -wqv -t "$window_id" @agent_inbox_window_count)" 'pane-exit hook recomputes rollup'

pass 'focus-based seen transition'
