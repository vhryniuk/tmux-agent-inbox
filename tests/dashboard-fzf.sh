#!/bin/sh

TEST_NAME='dashboard-fzf'; export TEST_NAME
. "$(dirname -- "$0")/test-helper.sh"

start_test_server
tmux_test new-session -d -s second -n review 'sleep 120'
second_pane=$(tmux_test display-message -p -t second:review '#{pane_id}')
tmp_dir=$(mktemp -d)
fifo="$tmp_dir/control-in"
control_pid=''

cleanup_fzf_test() {
    exec 3>&- 2>/dev/null || true
    [ -n "$control_pid" ] && kill "$control_pid" >/dev/null 2>&1 || true
    rm -rf "$tmp_dir"
    cleanup_test_server
}
trap cleanup_fzf_test EXIT INT TERM HUP

cat >"$tmp_dir/fake-fzf" <<'EOF'
#!/bin/sh
if [ -n "${TMUX_AGENT_INBOX_FZF_ARGS_FILE:-}" ]; then
    printf '%s\n' "$@" >>"$TMUX_AGENT_INBOX_FZF_ARGS_FILE"
fi
expected_key=''
for argument do
    case $argument in --expect=*) expected_key=${argument#--expect=} ;; esac
done
case ${TMUX_AGENT_INBOX_FAKE_FZF_MODE:-select} in
    kill)
        case $expected_key in
            *x*) awk -F '\t' '$1 == "pane" { print "x"; print; exit }' ;;
            y) awk -F '\t' '$1 == "kill" { print ""; print; exit }' ;;
        esac
        ;;
    cancel)
        case $expected_key in
            *x*)
                [ ! -e "$TMUX_AGENT_INBOX_FAKE_FZF_STATE_FILE" ] || exit 1
                awk -F '\t' '$1 == "pane" { print "x"; print; exit }'
                ;;
            y)
                : >"$TMUX_AGENT_INBOX_FAKE_FZF_STATE_FILE"
                awk -F '\t' '$1 == "cancel" { print ""; print; exit }'
                ;;
        esac
        ;;
    create-window)
        awk -F '\t' '$1 == "pane" { print "w"; print; exit }'
        ;;
    create-session)
        if [ -n "$expected_key" ]; then
            awk -F '\t' '$1 == "empty" { print "s"; print; exit }'
        else
            printf 'dashboard created\ncreate\tCreate session with this name\n'
        fi
        ;;
    *)
        awk -F '\t' '$1 == "pane" { print ""; print; exit }'
        ;;
esac
EOF
chmod +x "$tmp_dir/fake-fzf"

mkfifo "$fifo"
tmux -L "$TEST_SOCKET" -C attach-session -t main <"$fifo" >"$tmp_dir/control-out" 2>"$tmp_dir/control-err" &
control_pid=$!
exec 3>"$fifo"

tries=0
while [ -z "$(tmux_test list-clients -F '#{client_name}' 2>/dev/null || true)" ] && [ "$tries" -lt 20 ]; do
    sleep 0.05
    tries=$((tries + 1))
done

"$ROOT_DIR/scripts/agent-event.sh" --pane "$second_pane" blocked claude 'permission required'
fzf_args_file="$tmp_dir/fzf-args"
TMPDIR="$tmp_dir" TMUX_AGENT_INBOX_FZF_BIN="$tmp_dir/fake-fzf" \
    TMUX_AGENT_INBOX_FZF_ARGS_FILE="$fzf_args_file" "$ROOT_DIR/scripts/dashboard-fzf.sh"

fzf_args=$(cat "$fzf_args_file")
hotkey_color=$(printf '\033[38;2;125;211;167m')
shortcut_color=$(printf '\033[38;2;229;192;123m')
total_counter_color=$(printf '\033[38;2;237;243;239m')
blocked_counter_color=$(printf '\033[38;2;255;123;114m')
done_counter_color=$(printf '\033[38;2;126;231;135m')
working_counter_color=$(printf '\033[38;2;121;192;255m')
idle_counter_color=$(printf '\033[38;2;120;135;127m')
header_color=$(printf '\033[38;2;154;168;161m')
expected_navigation_hotkeys=$(printf '%s1%s jump · %sEnter%s open · %sf%s search · %ss%s new session · %sw%s new window\n%sTab%s collapse group · %sx%s kill · %sEsc%s close' \
    "$shortcut_color" "$header_color" "$hotkey_color" "$header_color" "$hotkey_color" "$header_color" \
    "$hotkey_color" "$header_color" "$hotkey_color" "$header_color" "$hotkey_color" "$header_color" \
    "$hotkey_color" "$header_color" "$hotkey_color" "$header_color")
expected_search_hotkeys=$(printf '%sCtrl-G%s return · %sEsc%s close' \
    "$hotkey_color" "$header_color" "$hotkey_color" "$header_color")
expected_total_counter=$(printf '%s1%s agent' "$total_counter_color" "$header_color")
expected_blocked_counter=$(printf '%s!%s Blocked %s1%s' \
    "$blocked_counter_color" "$header_color" "$blocked_counter_color" "$header_color")
expected_done_counter=$(printf '%s+%s Done %s0%s' \
    "$done_counter_color" "$header_color" "$done_counter_color" "$header_color")
expected_working_counter=$(printf '%s*%s Running %s0%s' \
    "$working_counter_color" "$header_color" "$working_counter_color" "$header_color")
expected_idle_counter=$(printf '%s-%s Idle %s0%s' \
    "$idle_counter_color" "$header_color" "$idle_counter_color" "$header_color")
assert_contains "$fzf_args" "$expected_navigation_hotkeys" 'fzf dashboard colors navigation keys without recoloring explanations'
assert_contains "$fzf_args" "$expected_search_hotkeys" 'fzf dashboard colors search keys without recoloring explanations'
assert_contains "$fzf_args" "$expected_total_counter" 'fzf dashboard highlights the total agent count'
assert_contains "$fzf_args" "$expected_blocked_counter" 'fzf dashboard colors blocked counters red'
assert_contains "$fzf_args" "$expected_done_counter" 'fzf dashboard colors done counters green'
assert_contains "$fzf_args" "$expected_working_counter" 'fzf dashboard colors running counters blue'
assert_contains "$fzf_args" "$expected_idle_counter" 'fzf dashboard colors idle counters gray'

leftover_state=$(find "$tmp_dir" -maxdepth 1 -type d -name 'tmux-agent-inbox.*' -print)
assert_eq '' "$leftover_state" 'fzf dashboard removes temporary group state on exit'
assert_eq second "$(tmux_test list-clients -F '#{client_session}')" 'fzf selection switches the attached client across sessions'
assert_eq blocked "$(pane_opt "$second_pane" @agent_inbox_state)" 'fzf navigation does not clear blocked state'

client_name=$(tmux_test list-clients -F '#{client_name}')
tmux_test switch-client -c "$client_name" -t main
shortcut_file="$tmp_dir/shortcuts"
tab=$(printf '\t')
second_session_id=$(tmux_test display-message -p -t second '#{session_id}')
printf '1%s%s%s%s\n' "$tab" "$second_pane" "$tab" "$second_session_id" >"$shortcut_file"
TMUX_AGENT_INBOX_SHORTCUT_FILE="$shortcut_file" "$ROOT_DIR/scripts/dashboard-jump-number.sh" 1
assert_eq second "$(tmux_test list-clients -F '#{client_session}')" 'number shortcut jumps directly to its agent'

tmux_test switch-client -c "$client_name" -t main
second_window_count=$(tmux_test list-windows -t second -F '#{window_id}' | wc -l | tr -d ' ')
TMUX_AGENT_INBOX_FAKE_FZF_MODE=create-window TMPDIR="$tmp_dir" \
    TMUX_AGENT_INBOX_FZF_BIN="$tmp_dir/fake-fzf" "$ROOT_DIR/scripts/dashboard-fzf.sh"
assert_eq "$((second_window_count + 1))" "$(tmux_test list-windows -t second -F '#{window_id}' | wc -l | tr -d ' ')" \
    'w creates a window in the selected agent session'
assert_eq second "$(tmux_test list-clients -F '#{client_session}')" 'new window action switches to its session'
assert_eq "$(tmux_test display-message -p -t "$second_pane" '#{pane_current_path}')" \
    "$(tmux_test display-message -p -t second '#{pane_current_path}')" \
    'new window inherits the selected pane working directory'

tmux_test switch-client -c "$client_name" -t main
TMUX_AGENT_INBOX_FAKE_FZF_MODE=cancel TMUX_AGENT_INBOX_FAKE_FZF_STATE_FILE="$tmp_dir/cancel-state" \
    TMPDIR="$tmp_dir" TMUX_AGENT_INBOX_FZF_BIN="$tmp_dir/fake-fzf" "$ROOT_DIR/scripts/dashboard-fzf.sh"
if ! tmux_test list-panes -a -F '#{pane_id}' | grep -Fqx "$second_pane"; then
    printf 'FAIL: cancelling dashboard kill removed the selected agent pane\n' >&2
    exit 1
fi

kill_fzf_args_file="$tmp_dir/kill-fzf-args"
TMUX_AGENT_INBOX_FAKE_FZF_MODE=kill TMPDIR="$tmp_dir" \
    TMUX_AGENT_INBOX_FZF_BIN="$tmp_dir/fake-fzf" \
    TMUX_AGENT_INBOX_FZF_ARGS_FILE="$kill_fzf_args_file" "$ROOT_DIR/scripts/dashboard-fzf.sh"
if tmux_test list-panes -a -F '#{pane_id}' | grep -Fqx "$second_pane"; then
    printf 'FAIL: confirmed dashboard kill left the selected agent pane alive\n' >&2
    exit 1
fi
assert_contains "$(cat "$kill_fzf_args_file")" 'Cancel is selected by default' 'dashboard kill confirmation defaults to cancel'

TMUX_AGENT_INBOX_FAKE_FZF_MODE=create-session TMPDIR="$tmp_dir" \
    TMUX_AGENT_INBOX_FZF_BIN="$tmp_dir/fake-fzf" "$ROOT_DIR/scripts/dashboard-fzf.sh"
assert_eq 'dashboard created' "$(tmux_test list-clients -F '#{client_session}')" \
    's creates and switches to the named session from an empty dashboard'
assert_eq 'dashboard created' "$(tmux_test display-message -p -t 'dashboard created' '#{session_name}')" \
    'new session action preserves a name containing spaces'

pass 'fzf dashboard navigation, create-session, create-window, and kill workflows'
