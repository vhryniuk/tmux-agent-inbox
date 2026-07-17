#!/bin/sh

TEST_NAME='next-switch'; export TEST_NAME
. "$(dirname -- "$0")/test-helper.sh"

start_test_server
tmux_test new-session -d -s second -n review 'sleep 120'
main_pane=$(tmux_test display-message -p -t main:work '#{pane_id}')
second_pane=$(tmux_test display-message -p -t second:review '#{pane_id}')
tmp_dir=$(mktemp -d)
fifo="$tmp_dir/control-in"
control_pid=''

cleanup_next_test() {
    if [ -n "$control_pid" ]; then
        kill "$control_pid" >/dev/null 2>&1 || true
    fi
    rm -rf "$tmp_dir"
    cleanup_test_server
}
trap cleanup_next_test EXIT INT TERM HUP

mkfifo "$fifo"
tmux -L "$TEST_SOCKET" -C attach-session -t main <"$fifo" >"$tmp_dir/control-out" 2>"$tmp_dir/control-err" &
control_pid=$!
exec 3>"$fifo"

tries=0
while [ -z "$(tmux_test list-clients -F '#{client_name}' 2>/dev/null || true)" ] && [ "$tries" -lt 20 ]; do
    sleep 0.05
    tries=$((tries + 1))
done

"$ROOT_DIR/scripts/agent-event.sh" --pane "$second_pane" blocked claude
printf 'run-shell "%s/scripts/next-attention.sh"\n' "$ROOT_DIR" >&3

tries=0
while [ "$(tmux_test list-clients -F '#{client_session}')" != second ] && [ "$tries" -lt 20 ]; do
    sleep 0.05
    tries=$((tries + 1))
done
assert_eq second "$(tmux_test list-clients -F '#{client_session}')" 'next attention switches attached client across sessions'
assert_eq blocked "$(pane_opt "$second_pane" @agent_inbox_state)" 'switching to blocked pane does not resolve it'

"$ROOT_DIR/scripts/agent-event.sh" --pane "$second_pane" working claude
"$ROOT_DIR/scripts/agent-event.sh" --pane "$main_pane" "done" codex
printf 'run-shell "%s/scripts/next-attention.sh"\n' "$ROOT_DIR" >&3

tries=0
while [ "$(tmux_test list-clients -F '#{client_session}')" != main ] && [ "$tries" -lt 20 ]; do
    sleep 0.05
    tries=$((tries + 1))
done
assert_eq main "$(tmux_test list-clients -F '#{client_session}')" 'next attention switches to completed pane'
tries=0
while [ "$(pane_opt "$main_pane" @agent_inbox_state)" != idle ] && [ "$tries" -lt 20 ]; do
    sleep 0.05
    tries=$((tries + 1))
done
assert_eq idle "$(pane_opt "$main_pane" @agent_inbox_state)" 'navigating to completed pane marks it seen'

pass 'cross-session next-attention workflow'
