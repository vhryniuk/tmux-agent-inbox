#!/bin/sh

TEST_NAME='dashboard'; export TEST_NAME
. "$(dirname -- "$0")/test-helper.sh"

start_test_server
"$ROOT_DIR/scripts/dashboard.sh" --native
messages=$(tmux_test show-messages)
assert_contains "$messages" 'agent inbox: no tracked agents' 'empty native dashboard reports no tracked agents'

tmux_test split-window -d -t main:work 'sleep 120'
tmux_test split-window -d -t main:work 'sleep 120'
tmux_test split-window -d -t main:work 'sleep 120'
panes=$(tmux_test list-panes -t main:work -F '#{pane_id}')
blocked_pane=$(printf '%s\n' "$panes" | sed -n '1p')
done_pane=$(printf '%s\n' "$panes" | sed -n '2p')
working_pane=$(printf '%s\n' "$panes" | sed -n '3p')
idle_pane=$(printf '%s\n' "$panes" | sed -n '4p')
"$ROOT_DIR/scripts/agent-event.sh" --pane "$blocked_pane" blocked claude 'approve command'
"$ROOT_DIR/scripts/agent-event.sh" --pane "$done_pane" "done" codex 'finished tests'
"$ROOT_DIR/scripts/agent-event.sh" --pane "$working_pane" working pi 'updating dashboard'
"$ROOT_DIR/scripts/agent-event.sh" --pane "$idle_pane" idle claude

output=$(TMUX_AGENT_INBOX_PRINT_DASHBOARD=1 "$ROOT_DIR/scripts/dashboard.sh")
assert_contains "$output" '@agent_inbox_name' 'dashboard filters pane rows by agent metadata'
assert_contains "$output" '@agent_inbox_window_count' 'dashboard filters window rows by rollup'
assert_contains "$output" '@agent_inbox_session_count' 'dashboard filters session rows by rollup'
assert_contains "$output" '@agent_inbox_summary' 'dashboard pane rows include summary'
assert_contains "$output" '[BLOCKED]' 'native dashboard uses explicit state labels'
assert_contains "$output" '[RUNNING]' 'native dashboard labels running agents'

fzf_output=$(TMUX_AGENT_INBOX_PRINT_FZF=1 TMUX_AGENT_INBOX_NO_COLOR=1 "$ROOT_DIR/scripts/dashboard.sh")
tab=$(printf '\t')
assert_contains "$fzf_output" "pane${tab}${blocked_pane}" 'fzf dashboard emits selectable pane records'
assert_contains "$fzf_output" '[1]' 'fzf dashboard numbers agents for quick switching'
assert_contains "$fzf_output" 'BLOCKED · 1' 'fzf dashboard groups blocked agents'
assert_contains "$fzf_output" 'DONE · 1' 'fzf dashboard groups completed agents'
assert_contains "$fzf_output" 'RUNNING · 1' 'fzf dashboard groups working agents'
assert_contains "$fzf_output" 'IDLE · 1' 'fzf dashboard groups idle agents'
assert_contains "$fzf_output" 'main 0:work' 'fzf agent rows include searchable session and window locations'
blocked_search=$(printf '%s\n' "$fzf_output" | awk -F "$tab" -v pane="$blocked_pane" '$1 == "pane" && $2 == pane { print $5; exit }')
blocked_display=$(printf '%s\n' "$fzf_output" | awk -F "$tab" -v pane="$blocked_pane" '$1 == "pane" && $2 == pane { print $6; exit }')
assert_contains "$blocked_search" "$blocked_pane" 'fzf agent rows remain searchable by tmux pane ID'
case $blocked_display in
    *"$blocked_pane"*)
        printf 'FAIL: fzf agent rows visibly expose the internal tmux pane ID\n' >&2
        exit 1
        ;;
esac

colored_fzf_output=$("$ROOT_DIR/scripts/dashboard-data.sh")
shortcut_color=$(printf '\033[1;38;2;229;192;123m')
color_reset=$(printf '\033[0m')
assert_contains "$colored_fzf_output" "${shortcut_color}[1]${color_reset}" 'fzf dashboard colors quick-switch numbers amber'

session_id=$(tmux_test display-message -p -t main '#{session_id}')
preview=$(TMUX_AGENT_INBOX_NO_COLOR=1 "$ROOT_DIR/scripts/dashboard-preview.sh" session "$session_id")
assert_contains "$preview" 'NEEDS ATTENTION · 4 agents' 'session preview reports aggregate count and urgency'
assert_contains "$preview" 'BLOCKED · 1' 'session preview groups blocked status'
assert_contains "$preview" 'DONE · 1' 'session preview groups done status'
assert_contains "$preview" 'RUNNING · 1' 'session preview groups running status'
assert_contains "$preview" 'IDLE · 1' 'session preview groups idle status'

next=$(TMUX_AGENT_INBOX_PRINT_NEXT=1 "$ROOT_DIR/scripts/next-attention.sh")
assert_eq "$blocked_pane" "$next" 'next-attention prefers blocked over done'

"$ROOT_DIR/scripts/agent-event.sh" --pane "$blocked_pane" working claude
next=$(TMUX_AGENT_INBOX_PRINT_NEXT=1 "$ROOT_DIR/scripts/next-attention.sh")
assert_eq "$done_pane" "$next" 'next-attention falls back to unseen completion'

"$ROOT_DIR/scripts/agent-event.sh" --pane "$done_pane" seen
TMUX_AGENT_INBOX_PRINT_NEXT=1 "$ROOT_DIR/scripts/next-attention.sh" >/dev/null

pass 'fzf and native dashboard formats and attention selection'
