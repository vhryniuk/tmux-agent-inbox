#!/bin/sh

TEST_NAME='plugin'; export TEST_NAME
. "$(dirname -- "$0")/test-helper.sh"

start_test_server
before_interval=$(tmux_test show-option -gv status-interval)
before_panes=$(tmux_test list-panes -a | wc -l | tr -d ' ')

tmux_test run-shell "$ROOT_DIR/tmux-agent-inbox.tmux"
tmux_test run-shell "$ROOT_DIR/tmux-agent-inbox.tmux"

after_interval=$(tmux_test show-option -gv status-interval)
after_panes=$(tmux_test list-panes -a | wc -l | tr -d ' ')
status_right=$(tmux_test show-option -gv status-right)
status_occurrences=$(printf '%s' "$status_right" | awk -F'tmux-agent-inbox/scripts/status.sh' '{print NF-1}')

assert_eq "$before_interval" "$after_interval" 'plugin does not change status interval'
assert_eq "$before_panes" "$after_panes" 'plugin does not create panes'
assert_eq 1 "$status_occurrences" 'plugin appends status command once'

keys=$(tmux_test list-keys -T prefix)
assert_contains "$keys" 'scripts/dashboard.sh' 'plugin binds dashboard'
assert_contains "$keys" 'scripts/next-attention.sh' 'plugin binds next attention'

session_hooks=$(tmux_test show-hooks -g)
window_hooks=$(tmux_test show-hooks -wg)
assert_contains "$session_hooks" 'after-select-pane[200]' 'session hook uses stable index'
assert_contains "$window_hooks" 'pane-exited[200]' 'window hook uses stable index'

# Validate custom and explicitly disabled bindings from a clean server.
tmux_test kill-server
start_test_server
tmux_test bind-key x display-message unrelated
tmux_test set-option -g status-right 'existing-status'
tmux_test set-option -g @agent-inbox-dashboard-key D
tmux_test set-option -g @agent-inbox-next-key ''
tmux_test set-option -g @agent-inbox-status off
tmux_test run-shell "$ROOT_DIR/tmux-agent-inbox.tmux"
keys=$(tmux_test list-keys -T prefix)
assert_contains "$keys" 'D       run-shell' 'custom dashboard binding is installed'
assert_contains "$keys" 'display-message unrelated' 'unrelated binding is preserved'
case $keys in
    *'scripts/next-attention.sh'*) printf 'FAIL: disabled next binding was installed\n' >&2; exit 1 ;;
esac
assert_eq existing-status "$(tmux_test show-option -gv status-right)" 'disabled status preserves existing content'

pass 'plugin loading is non-invasive and idempotent'
