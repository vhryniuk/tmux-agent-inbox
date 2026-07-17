#!/bin/sh

TEST_NAME='adversarial'; export TEST_NAME
. "$(dirname -- "$0")/test-helper.sh"

marker="${TMPDIR:-/tmp}/agent_inbox_marker_$$"
tmp_dir=$(mktemp -d)
control_pid=''
rm -f "$marker"

cleanup_adversarial_test() {
    exec 3>&- 2>/dev/null || true
    [ -n "$control_pid" ] && kill "$control_pid" >/dev/null 2>&1 || true
    rm -rf "$tmp_dir" "$marker"
    cleanup_test_server
}
trap cleanup_adversarial_test EXIT INT TERM HUP

session_name="odd space 'quote' #(printf bad) #{session_name}"
window_name='window "double" #(printf bad) #{window_name}'
# A doubled # is tmux's literal escape in command arguments. The stored names
# contain the single-# adversarial text asserted below.
session_create_name="odd space 'quote' ##(printf bad) ##{session_name}"
window_create_name='window "double" ##(printf bad) ##{window_name}'
tmux -L "$TEST_SOCKET" -f /dev/null new-session -d -s "$session_create_name" -n "$window_create_name" 'sleep 120'
# Use the stable pane ID from an unfiltered listing; unusual names are data,
# not target expressions.
pane=$(tmux_test list-panes -a -F '#{pane_id}' | head -1)
agent_name='pi|$(printf bad)|#{pane_id}'
summary="quote ' double \" ; \\ "'$(touch '"$marker"') #(touch '"$marker"') #{session_name}'

"$ROOT_DIR/scripts/agent-event.sh" --pane "$pane" blocked "$agent_name" "$summary"
assert_eq "$agent_name" "$(pane_opt "$pane" @agent_inbox_name)" 'agent label is stored literally'
assert_eq "$summary" "$(pane_opt "$pane" @agent_inbox_summary)" 'summary is stored literally'
assert_eq "$session_name" "$(tmux_test display-message -p -t "$pane" '#{session_name}')" 'unusual session name remains literal'
assert_eq "$window_name" "$(tmux_test display-message -p -t "$pane" '#{window_name}')" 'unusual window name remains literal'

"$ROOT_DIR/scripts/status.sh" >/dev/null
TMUX_AGENT_INBOX_PRINT_DASHBOARD=1 "$ROOT_DIR/scripts/dashboard.sh" >/dev/null
TMUX_AGENT_INBOX_PRINT_FZF=1 "$ROOT_DIR/scripts/dashboard.sh" >/dev/null
TMUX_AGENT_INBOX_PRINT_NEXT=1 "$ROOT_DIR/scripts/next-attention.sh" >/dev/null
"$ROOT_DIR/scripts/recompute-rollups.sh"

# Exercise actual native choose-tree fallback rendering with an attached control
# client; merely printing the generated format would not detect recursive expansion.
tmux_test set-option -g @agent-inbox-dashboard native
session_id=$(tmux_test display-message -p -t "$pane" '#{session_id}')
fifo="$tmp_dir/control-in"
mkfifo "$fifo"
tmux -L "$TEST_SOCKET" -C attach-session -t "$session_id" <"$fifo" >"$tmp_dir/control-out" 2>"$tmp_dir/control-err" &
control_pid=$!
exec 3>"$fifo"
tries=0
while [ -z "$(tmux_test list-clients -F '#{client_name}' 2>/dev/null || true)" ] && [ "$tries" -lt 20 ]; do
    sleep 0.05
    tries=$((tries + 1))
done
printf 'run-shell "%s/scripts/dashboard.sh"\n' "$ROOT_DIR" >&3
tries=0
while [ "$(tmux_test display-message -p -t "$pane" '#{pane_in_mode}')" -eq 0 ] && [ "$tries" -lt 20 ]; do
    sleep 0.05
    tries=$((tries + 1))
done
assert_eq 1 "$(tmux_test display-message -p -t "$pane" '#{pane_in_mode}')" 'native dashboard rendered adversarial metadata'

[ ! -e "$marker" ] || {
    printf 'FAIL: adversarial value executed a command and created %s\n' "$marker" >&2
    exit 1
}
assert_eq blocked "$(pane_opt "$pane" @agent_inbox_state)" 'adversarial values do not corrupt state parsing'

pass 'adversarial names and summaries remain data'
