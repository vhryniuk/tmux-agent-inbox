#!/bin/sh

TEST_NAME='notifications'; export TEST_NAME
. "$(dirname -- "$0")/test-helper.sh"
. "$ROOT_DIR/scripts/lib.sh"

assert_eq bell "$(notification_channels smart 'attached,focused,UTF-8')" 'smart mode uses bell for a focused client'
assert_eq desktop "$(notification_channels smart 'attached,UTF-8')" 'smart mode uses desktop notification for an unfocused client'
assert_eq 'bell desktop' "$(notification_channels both 'attached,focused,UTF-8')" 'both mode always uses both channels'

log_file=$(mktemp "${TMPDIR:-/tmp}/agent-inbox-notifications.XXXXXX")
cleanup_notification_test() {
    rm -f "$log_file"
    cleanup_test_server
}
trap cleanup_notification_test EXIT INT TERM HUP
export TMUX_AGENT_INBOX_NOTIFY_LOG=$log_file

start_test_server
pane=$(tmux_test display-message -p -t main:work '#{pane_id}')
event="$ROOT_DIR/scripts/agent-event.sh"
tmux_test set-option -g @agent-inbox-notify smart

"$event" --pane "$pane" working pi 'running tests'
assert_eq 0 "$(wc -l <"$log_file" | tr -d ' ')" 'working does not notify'

"$event" --pane "$pane" blocked pi 'approve command'
assert_eq 1 "$(wc -l <"$log_file" | tr -d ' ')" 'entering blocked emits one notification'
assert_contains "$(cat "$log_file")" 'pi needs attention: approve command (main:0.0)' 'blocked notification is descriptive'

"$event" --pane "$pane" blocked pi 'still waiting'
assert_eq 1 "$(wc -l <"$log_file" | tr -d ' ')" 'updates while already blocked do not notify again'

"$event" --pane "$pane" working pi
"$event" --pane "$pane" blocked pi 'new approval'
assert_eq 2 "$(wc -l <"$log_file" | tr -d ' ')" 'a later blocked transition emits a new one-shot notification'

"$event" --pane "$pane" working pi
"$event" --pane "$pane" done pi 'tests passed'
assert_eq 3 "$(wc -l <"$log_file" | tr -d ' ')" 'background completion emits one notification'
assert_contains "$(tail -1 "$log_file")" 'pi finished: tests passed' 'completion notification is descriptive'

"$event" --pane "$pane" done pi 'updated summary'
assert_eq 3 "$(wc -l <"$log_file" | tr -d ' ')" 'updates while already done do not notify again'
"$event" --pane "$pane" seen
assert_eq 3 "$(wc -l <"$log_file" | tr -d ' ')" 'marking a completion seen does not notify'

# The feature is opt-in and disabled mode must remain silent.
tmux_test set-option -g @agent-inbox-notify off
"$event" --pane "$pane" working pi
"$event" --pane "$pane" blocked pi disabled
assert_eq 3 "$(wc -l <"$log_file" | tr -d ' ')" 'disabled notifications remain silent'

# The removed message-only mode must not silently behave like another mode.
tmux_test set-option -g @agent-inbox-notify message
"$event" --pane "$pane" working pi
"$event" --pane "$pane" blocked pi 'removed mode'
assert_eq 3 "$(wc -l <"$log_file" | tr -d ' ')" 'removed message mode emits nothing'

pass 'one-shot attention notifications'
