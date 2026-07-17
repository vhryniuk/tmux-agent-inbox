#!/bin/sh

TEST_NAME='status'; export TEST_NAME
. "$(dirname -- "$0")/test-helper.sh"

start_test_server
tmux_test split-window -d -t main:work 'sleep 120'
tmux_test split-window -d -t main:work 'sleep 120'
tmux_test split-window -d -t main:work 'sleep 120'
panes=$(tmux_test list-panes -t main:work -F '#{pane_id}')
p1=$(printf '%s\n' "$panes" | sed -n '1p')
p2=$(printf '%s\n' "$panes" | sed -n '2p')
p3=$(printf '%s\n' "$panes" | sed -n '3p')
p4=$(printf '%s\n' "$panes" | sed -n '4p')
event="$ROOT_DIR/scripts/agent-event.sh"
status="$ROOT_DIR/scripts/status.sh"

assert_eq '' "$($status)" 'empty server has no status segment'
"$event" --pane "$p1" blocked claude
blocked_only=$($status)
assert_contains "$blocked_only" 'agents' 'badge status includes a distinct label'
assert_contains "$blocked_only" 'bg=#111713' 'badge status uses one shared dark background'
assert_contains "$blocked_only" 'fg=#ff7b72' 'blocked count uses a red foreground'
assert_contains "$blocked_only" '! 1' 'blocked-only status renders and exits successfully'
"$event" --pane "$p2" "done" codex
"$event" --pane "$p3" working claude
"$event" --pane "$p4" idle codex

output=$($status)
assert_contains "$output" '! 1' 'ASCII status counts blocked panes'
assert_contains "$output" '+ 1' 'ASCII status counts unseen completions'
assert_contains "$output" '* 1' 'ASCII status counts working panes'
assert_contains "$output" 'fg=#7ee787' 'done count uses a green foreground'
assert_contains "$output" 'fg=#79c0ff' 'working count uses a blue foreground'
case $output in
    *'bg=#351d20'*|*'bg=#173322'*|*'bg=#172b3b'*)
        printf 'FAIL: status states rendered as unrelated background tiles\n' >&2
        exit 1
        ;;
esac

"$event" --pane "$p2" seen
output=$($status)
case $output in
    *'+ 1'*) printf 'FAIL: seen completion remained in status\n' >&2; exit 1 ;;
esac

tmux_test set-option -g @agent-inbox-ascii off
"$event" --pane "$p2" "done" codex
output=$($status)
assert_contains "$output" '✓ 1' 'Unicode mode uses completion icon'
assert_contains "$output" '● 1' 'Unicode mode uses working icon'

tmux_test set-option -g @agent-inbox-status-style plain
plain_output=$($status)
assert_contains "$plain_output" 'agents' 'plain style remains available'
assert_contains "$plain_output" '✓1' 'plain style retains compact icon counts'

pass 'pane-level status summary'
