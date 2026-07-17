#!/bin/sh

TEST_NAME='adapters'; export TEST_NAME
. "$(dirname -- "$0")/test-helper.sh"

start_test_server
pane=$(tmux_test display-message -p -t main:work '#{pane_id}')
export TMUX_PANE=$pane

printf '{}' | "$ROOT_DIR/hooks/claude.sh" UserPromptSubmit
assert_eq working "$(pane_opt "$pane" @agent_inbox_state)" 'Claude prompt maps to working'
printf '{"notification_type":"permission_prompt"}' | "$ROOT_DIR/hooks/claude.sh" Notification
assert_eq blocked "$(pane_opt "$pane" @agent_inbox_state)" 'Claude permission notification maps to blocked'
printf '{}' | "$ROOT_DIR/hooks/claude.sh" PostToolUse
assert_eq working "$(pane_opt "$pane" @agent_inbox_state)" 'Claude tool completion clears blocked state'
printf '{}' | "$ROOT_DIR/hooks/claude.sh" PermissionRequest
printf '{}' | "$ROOT_DIR/hooks/claude.sh" PostToolUseFailure
assert_eq working "$(pane_opt "$pane" @agent_inbox_state)" 'Claude tool failure clears blocked state'
printf '{}' | "$ROOT_DIR/hooks/claude.sh" Stop
assert_eq "done" "$(pane_opt "$pane" @agent_inbox_state)" 'Claude stop maps to done'
printf '{}' | "$ROOT_DIR/hooks/claude.sh" SessionEnd
assert_eq '' "$(pane_opt "$pane" @agent_inbox_name)" 'Claude end clears metadata'

printf '{}' | "$ROOT_DIR/hooks/codex.sh" SessionStart
assert_eq idle "$(pane_opt "$pane" @agent_inbox_state)" 'Codex start maps to idle'
printf '{}' | "$ROOT_DIR/hooks/codex.sh" PermissionRequest
assert_eq blocked "$(pane_opt "$pane" @agent_inbox_state)" 'Codex permission maps to blocked'
printf '{}' | "$ROOT_DIR/hooks/codex.sh" Stop
assert_eq "done" "$(pane_opt "$pane" @agent_inbox_state)" 'Codex stop maps to done'

printf '{}' | "$ROOT_DIR/hooks/codex.sh" UnknownEvent
assert_eq "done" "$(pane_opt "$pane" @agent_inbox_state)" 'unknown adapter event is a no-op'

unset TMUX_PANE
printf '{}' | "$ROOT_DIR/hooks/claude.sh" UserPromptSubmit
printf '{}' | "$ROOT_DIR/hooks/codex.sh" UserPromptSubmit

pass 'Claude and Codex adapters'
