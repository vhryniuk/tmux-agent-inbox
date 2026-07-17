#!/bin/sh

TEST_NAME='doctor'; export TEST_NAME
. "$(dirname -- "$0")/test-helper.sh"

start_test_server
pane=$(tmux_test display-message -p -t main:work '#{pane_id}')
tmux_test run-shell "$ROOT_DIR/tmux-agent-inbox.tmux"
"$ROOT_DIR/scripts/agent-event.sh" --pane "$pane" working pi

output=$(TMUX_AGENT_INBOX_SKIP_CONFIG_CHECKS=1 "$ROOT_DIR/scripts/doctor.sh")
assert_contains "$output" '[PASS] tmux server is reachable' 'doctor reaches isolated tmux server'
assert_contains "$output" '[PASS] dashboard binding: prefix+o' 'doctor checks dashboard binding'
assert_contains "$output" '[PASS] next-attention binding: prefix+n' 'doctor checks next binding'
assert_contains "$output" '[PASS] status integration is not duplicated' 'doctor checks status integration'
assert_contains "$output" '[PASS] 1 tracked pane(s) have valid metadata' 'doctor validates pane metadata'
assert_contains "$output" '[PASS] window and session roll-up counts are current' 'doctor validates rollups'
assert_contains "$output" '0 failure' 'doctor reports no failures'

pass 'installation doctor'
