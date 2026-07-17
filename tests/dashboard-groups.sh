#!/bin/sh

TEST_NAME='dashboard-groups'; export TEST_NAME
. "$(dirname -- "$0")/test-helper.sh"

state_dir=$(mktemp -d "${TMPDIR:-/tmp}/agent-inbox-groups.XXXXXX")
cleanup_group_test() {
    rm -rf "$state_dir"
    cleanup_test_server
}
trap cleanup_group_test EXIT INT TERM HUP

start_test_server
tmux_test split-window -d -t main:work 'sleep 120'
panes=$(tmux_test list-panes -t main:work -F '#{pane_id}')
first_pane=$(printf '%s\n' "$panes" | sed -n '1p')
second_pane=$(printf '%s\n' "$panes" | sed -n '2p')
session_id=$(tmux_test display-message -p -t main '#{session_id}')
state_file="$state_dir/collapsed"
: >"$state_file"
export TMUX_AGENT_INBOX_COLLAPSED_FILE=$state_file

"$ROOT_DIR/scripts/agent-event.sh" --pane "$first_pane" blocked claude
"$ROOT_DIR/scripts/agent-event.sh" --pane "$second_pane" working pi

expanded=$(TMUX_AGENT_INBOX_NO_COLOR=1 "$ROOT_DIR/scripts/dashboard-data.sh")
assert_contains "$expanded" "$first_pane" 'expanded dashboard includes pane rows'
assert_contains "$expanded" "status$(printf '\t')blocked" 'dashboard includes status group rows'

"$ROOT_DIR/scripts/dashboard-toggle-group.sh" session "$session_id"
collapsed_session=$(TMUX_AGENT_INBOX_NO_COLOR=1 "$ROOT_DIR/scripts/dashboard-data.sh")
assert_contains "$collapsed_session" "session$(printf '\t')$session_id" 'collapsed session keeps its group row'
case $collapsed_session in
    *"pane$(printf '\t')"*)
        printf 'FAIL: collapsed session still includes pane rows\n' >&2
        exit 1
        ;;
esac

"$ROOT_DIR/scripts/dashboard-toggle-group.sh" session "$session_id"
reopened_session=$(TMUX_AGENT_INBOX_NO_COLOR=1 "$ROOT_DIR/scripts/dashboard-data.sh")
assert_contains "$reopened_session" "$first_pane" 'Tab reopens a collapsed session group'

"$ROOT_DIR/scripts/dashboard-toggle-group.sh" status blocked "$session_id"
collapsed_status=$(TMUX_AGENT_INBOX_NO_COLOR=1 "$ROOT_DIR/scripts/dashboard-data.sh")
assert_contains "$collapsed_status" "status$(printf '\t')blocked" 'collapsed status keeps its group row'
case $collapsed_status in
    *"pane$(printf '\t')$first_pane"*)
        printf 'FAIL: collapsed status still includes its pane rows\n' >&2
        exit 1
        ;;
esac
assert_contains "$collapsed_status" "$second_pane" 'collapsing one status leaves other status groups open'

"$ROOT_DIR/scripts/dashboard-toggle-group.sh" pane "$first_pane" "$session_id"
assert_contains "$(cat "$state_file")" "${session_id}:blocked" 'Tab on an agent leaves its project status state unchanged'

pass 'fzf dashboard project/status collapse workflow'
