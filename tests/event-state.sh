#!/bin/sh

TEST_NAME='event-state'; export TEST_NAME
. "$(dirname -- "$0")/test-helper.sh"

start_test_server
pane=$(tmux_test display-message -p -t main:work '#{pane_id}')
event="$ROOT_DIR/scripts/agent-event.sh"

"$event" --pane "$pane" working claude 'running tests'
assert_eq claude "$(pane_opt "$pane" @agent_inbox_name)" 'working stores agent name'
assert_eq working "$(pane_opt "$pane" @agent_inbox_state)" 'working stores state'
assert_eq seen "$(pane_opt "$pane" @agent_inbox_attention)" 'working is not an attention item'
assert_eq 'running tests' "$(pane_opt "$pane" @agent_inbox_summary)" 'summary preserves spaces'

"$event" --pane "$pane" blocked claude 'approve command'
assert_eq blocked "$(pane_opt "$pane" @agent_inbox_state)" 'blocked stores state'
assert_eq unseen "$(pane_opt "$pane" @agent_inbox_attention)" 'blocked requests attention'

# Detached test sessions are not visible, so completion becomes unseen.
"$event" --pane "$pane" "done" claude finished
assert_eq "done" "$(pane_opt "$pane" @agent_inbox_state)" 'background completion stores done'
assert_eq unseen "$(pane_opt "$pane" @agent_inbox_attention)" 'background completion is unseen'

"$event" --pane "$pane" seen
assert_eq idle "$(pane_opt "$pane" @agent_inbox_state)" 'seen completion becomes idle'
assert_eq seen "$(pane_opt "$pane" @agent_inbox_attention)" 'seen completion consumes attention'

"$event" --pane "$pane" blocked claude
"$event" --pane "$pane" seen
assert_eq blocked "$(pane_opt "$pane" @agent_inbox_state)" 'seen never resolves blocked state'

if "$event" --pane "$pane" invalid claude >/dev/null 2>&1; then
    printf 'FAIL: invalid event unexpectedly succeeded\n' >&2
    exit 1
fi
assert_eq blocked "$(pane_opt "$pane" @agent_inbox_state)" 'invalid event does not mutate state'

"$event" --pane "$pane" clear
assert_eq '' "$(pane_opt "$pane" @agent_inbox_name)" 'clear removes name'
assert_eq '' "$(pane_opt "$pane" @agent_inbox_state)" 'clear removes state'
pane_options=$(tmux_test show-options -p -t "$pane")
case $pane_options in
    *'@agent_inbox_'*) printf 'FAIL: clear left namespaced pane options\n' >&2; exit 1 ;;
esac

"$event" --pane %99999 "done" claude

pass 'pane event state machine'
