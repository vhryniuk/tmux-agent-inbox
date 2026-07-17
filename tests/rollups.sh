#!/bin/sh

TEST_NAME='rollups'; export TEST_NAME
. "$(dirname -- "$0")/test-helper.sh"

start_test_server 'project one' 'work area'
tmux_test split-window -d -t 'project one:work area' 'sleep 120'
tmux_test new-window -d -t 'project one' -n review 'sleep 120'
tmux_test new-session -d -s second -n tests 'sleep 120'

event="$ROOT_DIR/scripts/agent-event.sh"
panes=$(tmux_test list-panes -t 'project one:work area' -F '#{pane_id}')
p1=$(printf '%s\n' "$panes" | head -1)
p2=$(printf '%s\n' "$panes" | tail -1)
p3=$(tmux_test display-message -p -t 'project one:review' '#{pane_id}')
p4=$(tmux_test display-message -p -t second:tests '#{pane_id}')

"$event" --pane "$p1" working claude
"$event" --pane "$p2" blocked codex
"$event" --pane "$p3" idle claude
"$event" --pane "$p4" "done" codex

work_id=$(tmux_test display-message -p -t 'project one:work area' '#{window_id}')
project_id=$(tmux_test display-message -p -t 'project one' '#{session_id}')
second_id=$(tmux_test display-message -p -t second '#{session_id}')

assert_eq blocked "$(tmux_test show-option -wqv -t "$work_id" @agent_inbox_window_state)" 'window rolls up highest urgency'
assert_eq 2 "$(tmux_test show-option -wqv -t "$work_id" @agent_inbox_window_count)" 'window counts panes'
assert_eq blocked "$(tmux_test show-option -qv -t "$project_id" @agent_inbox_session_state)" 'session rolls up windows'
assert_eq 3 "$(tmux_test show-option -qv -t "$project_id" @agent_inbox_session_count)" 'session counts all agent panes'
assert_eq "done" "$(tmux_test show-option -qv -t "$second_id" @agent_inbox_session_state)" 'second session has independent rollup'

"$event" --pane "$p2" clear
assert_eq working "$(tmux_test show-option -wqv -t "$work_id" @agent_inbox_window_state)" 'clearing urgent pane lowers rollup'

"$event" --pane "$p1" clear
review_id=$(tmux_test display-message -p -t 'project one:review' '#{window_id}')
assert_eq '' "$(tmux_test show-option -wqv -t "$work_id" @agent_inbox_window_state 2>/dev/null || true)" 'empty window clears rollup'
assert_eq idle "$(tmux_test show-option -qv -t "$project_id" @agent_inbox_session_state)" 'remaining window controls session rollup'
assert_eq 1 "$(tmux_test show-option -wqv -t "$review_id" @agent_inbox_window_count)" 'space-containing names are handled via IDs'

pass 'window and session rollups'
