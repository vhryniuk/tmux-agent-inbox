#!/bin/sh

set -u

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
ROOT_DIR=$(CDPATH='' cd -- "$SCRIPT_DIR/.." && pwd)
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"

passes=0
warnings=0
failures=0

pass() {
    passes=$((passes + 1))
    printf '[PASS] %s\n' "$1"
}

warn() {
    warnings=$((warnings + 1))
    printf '[WARN] %s\n' "$1"
}

fail() {
    failures=$((failures + 1))
    printf '[FAIL] %s\n' "$1"
}

info() {
    printf '[INFO] %s\n' "$1"
}

check_executable() {
    if [ -x "$1" ]; then
        pass "executable: ${1#$ROOT_DIR/}"
    else
        fail "missing or non-executable: $1"
    fi
}

check_binding() {
    key=$1
    expected_script=$2
    label=$3

    if [ -z "$key" ]; then
        info "$label binding is disabled"
        return
    fi

    binding=$(tmux_cmd list-keys -T prefix "$key" 2>/dev/null || true)
    case $binding in
        *"$expected_script"*) pass "$label binding: prefix+$key" ;;
        '') fail "$label binding prefix+$key is missing" ;;
        *) fail "$label binding prefix+$key is owned by another command" ;;
    esac
}

check_hook() {
    scope=$1
    hook_name=$2
    expected_script=$3

    if [ "$scope" = window ]; then
        hooks=$(tmux_cmd show-hooks -wg 2>/dev/null || true)
    else
        hooks=$(tmux_cmd show-hooks -g 2>/dev/null || true)
    fi

    case $hooks in
        *"$hook_name"*"$expected_script"*) pass "hook: $hook_name" ;;
        *) fail "missing hook: $hook_name" ;;
    esac
}

count_live_agents() {
    target=$1
    now=$2
    scope=${3:-window}
    count=0
    if [ "$scope" = session ]; then
        rows=$(tmux_cmd list-panes -s -t "$target" \
            -F '#{@agent_inbox_name}|#{@agent_inbox_snoozed_until}' 2>/dev/null || true)
    else
        rows=$(tmux_cmd list-panes -t "$target" \
            -F '#{@agent_inbox_name}|#{@agent_inbox_snoozed_until}' 2>/dev/null || true)
    fi
    while IFS='|' read -r name snoozed_until; do
        [ -n "$name" ] || continue
        if is_positive_integer "$snoozed_until" && [ "$snoozed_until" -gt "$now" ]; then
            continue
        fi
        count=$((count + 1))
    done <<EOF
$rows
EOF
    printf '%s\n' "$count"
}

printf 'tmux-agent-inbox doctor\n'
printf 'root: %s\n\n' "$ROOT_DIR"

printf '%s\n' 'Core'
if command -v "$TMUX_BIN" >/dev/null 2>&1; then
    tmux_version=$(tmux_cmd -V 2>/dev/null || "$TMUX_BIN" -V 2>/dev/null || true)
    [ -n "$tmux_version" ] && pass "$tmux_version available" || fail 'tmux version unavailable'
else
    tmux_version=''
    fail "tmux executable not found: $TMUX_BIN"
fi

numeric_version=$(printf '%s' "$tmux_version" | sed 's/^tmux //; s/[^0-9.].*$//')
major=${numeric_version%%.*}
minor=${numeric_version#*.}
minor=${minor%%.*}
if is_positive_integer "$major" && is_positive_integer "$minor"; then
    if [ "$major" -gt 3 ] || { [ "$major" -eq 3 ] && [ "$minor" -ge 2 ]; }; then
        pass "tmux version is at least tentative minimum 3.2"
    else
        fail "tmux $numeric_version is older than tentative minimum 3.2"
    fi
else
    warn "could not parse tmux version: $tmux_version"
fi

if tmux_cmd list-sessions >/dev/null 2>&1; then
    pass 'tmux server is reachable'
else
    fail 'tmux server is not reachable'
fi

for script in \
    "$SCRIPT_DIR/agent-event.sh" \
    "$SCRIPT_DIR/dashboard.sh" \
    "$SCRIPT_DIR/dashboard-data.sh" \
    "$SCRIPT_DIR/dashboard-fzf.sh" \
    "$SCRIPT_DIR/dashboard-jump-number.sh" \
    "$SCRIPT_DIR/dashboard-preview.sh" \
    "$SCRIPT_DIR/dashboard-toggle-group.sh" \
    "$SCRIPT_DIR/mark-seen.sh" \
    "$SCRIPT_DIR/next-attention.sh" \
    "$SCRIPT_DIR/notify.sh" \
    "$SCRIPT_DIR/recompute-rollups.sh" \
    "$SCRIPT_DIR/status.sh"
do
    check_executable "$script"
done

dashboard_mode=$(global_option @agent-inbox-dashboard auto)
fzf_candidate=${TMUX_AGENT_INBOX_FZF_BIN:-fzf}
fzf_path=$(command -v "$fzf_candidate" 2>/dev/null || true)
case $dashboard_mode in
    native)
        info 'dashboard mode: native choose-tree'
        ;;
    auto)
        if [ -n "$fzf_path" ]; then
            fzf_version=$("$fzf_path" --version 2>/dev/null || true)
            pass "dashboard mode: fzf auto-detected${fzf_version:+ ($fzf_version)}"
        else
            info 'dashboard mode: native fallback (optional fzf not found)'
        fi
        ;;
    fzf)
        if [ -n "$fzf_path" ]; then
            fzf_version=$("$fzf_path" --version 2>/dev/null || true)
            pass "dashboard mode: fzf${fzf_version:+ ($fzf_version)}"
        else
            fail 'dashboard mode is fzf but fzf is not available'
        fi
        ;;
    *)
        fail "invalid @agent-inbox-dashboard value: $dashboard_mode"
        ;;
esac

notify_mode=$(global_option @agent-inbox-notify off)
case $notify_mode in
    off) info 'one-shot attention notifications are disabled' ;;
    bell|desktop|both) pass "one-shot attention notification mode: $notify_mode" ;;
    smart)
        pass 'one-shot attention notification mode: smart'
        if [ "$(tmux_cmd show-option -gqv focus-events 2>/dev/null || true)" = on ]; then
            pass 'tmux focus events are enabled for smart notifications'
        else
            warn 'smart notifications need tmux focus-events on to detect focused terminals'
        fi
        ;;
    *) fail "invalid @agent-inbox-notify value: $notify_mode" ;;
esac

printf '\n%s\n' 'Live tmux integration'
dashboard_key=$(global_option @agent-inbox-dashboard-key o)
next_key=$(global_option @agent-inbox-next-key n)
check_binding "$dashboard_key" "$SCRIPT_DIR/dashboard.sh" dashboard
check_binding "$next_key" "$SCRIPT_DIR/next-attention.sh" next-attention

check_hook session 'after-select-pane[200]' "$SCRIPT_DIR/mark-seen.sh"
check_hook session 'after-select-window[200]' "$SCRIPT_DIR/mark-seen.sh"
check_hook session 'client-session-changed[200]' "$SCRIPT_DIR/mark-seen.sh"
check_hook session 'after-kill-pane[200]' "$SCRIPT_DIR/recompute-rollups.sh"
check_hook window 'pane-exited[200]' "$SCRIPT_DIR/recompute-rollups.sh"

status_right=$(tmux_cmd show-option -gqv status-right 2>/dev/null || true)
case $status_right in
    *"$SCRIPT_DIR/status.sh"*) pass 'status-right contains status.sh exactly once or more' ;;
    *)
        if [ "$(global_option @agent-inbox-status on)" = off ]; then
            info 'status integration is disabled'
        else
            fail 'status integration is enabled but status.sh is absent from status-right'
        fi
        ;;
esac
status_occurrences=$(printf '%s' "$status_right" | awk -v marker="$SCRIPT_DIR/status.sh" '
    BEGIN { count = 0 }
    { rest = $0; while ((at = index(rest, marker)) > 0) { count++; rest = substr(rest, at + length(marker)) } }
    END { print count }
')
if [ "$status_occurrences" -gt 1 ]; then
    fail "status.sh appears $status_occurrences times in status-right"
elif [ "$status_occurrences" -eq 1 ]; then
    pass 'status integration is not duplicated'
fi

printf '\n%s\n' 'Adapter configuration'
if [ "${TMUX_AGENT_INBOX_SKIP_CONFIG_CHECKS:-0}" = 1 ]; then
    info 'adapter configuration checks skipped by environment'
else
    pi_settings="$HOME/.pi/agent/settings.json"
    claude_settings="$HOME/.claude/settings.json"
    codex_hooks="$HOME/.codex/hooks.json"

    if [ -f "$pi_settings" ] && grep -Fq "$ROOT_DIR/integrations/pi.ts" "$pi_settings"; then
        pass "Pi extension configured: $pi_settings"
    else
        info 'Pi extension is not configured'
    fi

    if [ -f "$claude_settings" ] && grep -Fq "$ROOT_DIR/hooks/claude.sh" "$claude_settings"; then
        pass "Claude hooks configured: $claude_settings"
    else
        info 'Claude hooks are not configured'
    fi

    if [ -f "$codex_hooks" ] && grep -Fq "$ROOT_DIR/hooks/codex.sh" "$codex_hooks"; then
        pass "Codex hooks configured: $codex_hooks"
    else
        info 'Codex hooks are not configured (optional)'
    fi
fi

printf '\n%s\n' 'Pane metadata and roll-ups'
now=$(now_epoch)
tracked=0
malformed=0
pane_rows=$(tmux_cmd list-panes -a \
    -F '#{pane_id}|#{session_name}:#{window_index}.#{pane_index}|#{@agent_inbox_name}|#{@agent_inbox_state}|#{@agent_inbox_attention}' \
    2>/dev/null || true)
while IFS='|' read -r pane_id location name state attention; do
    [ -n "$pane_id" ] || continue
    if [ -z "$name$state$attention" ]; then
        continue
    fi

    tracked=$((tracked + 1))
    case $state in working|blocked|done|idle) ;; *) malformed=$((malformed + 1)) ;; esac
    case $attention in seen|unseen) ;; *) malformed=$((malformed + 1)) ;; esac
    if [ -z "$name" ]; then
        malformed=$((malformed + 1))
    fi
    info "$pane_id $location agent=${name:-missing} state=${state:-missing} attention=${attention:-missing}"
done <<EOF
$pane_rows
EOF

if [ "$tracked" -eq 0 ]; then
    info 'no panes are currently tracked'
elif [ "$malformed" -eq 0 ]; then
    pass "$tracked tracked pane(s) have valid metadata"
else
    fail "$malformed malformed pane metadata field(s) found"
fi

window_mismatches=0
window_ids=$(tmux_cmd list-windows -a -F '#{window_id}' 2>/dev/null || true)
while IFS= read -r window_id; do
    [ -n "$window_id" ] || continue
    expected=$(count_live_agents "$window_id" "$now")
    stored=$(tmux_cmd show-option -wqv -t "$window_id" @agent_inbox_window_count 2>/dev/null || true)
    [ -n "$stored" ] || stored=0
    [ "$expected" = "$stored" ] || window_mismatches=$((window_mismatches + 1))
done <<EOF
$window_ids
EOF

session_mismatches=0
session_ids=$(tmux_cmd list-sessions -F '#{session_id}' 2>/dev/null || true)
while IFS= read -r session_id; do
    [ -n "$session_id" ] || continue
    expected=$(count_live_agents "$session_id" "$now" session)
    stored=$(tmux_cmd show-option -qv -t "$session_id" @agent_inbox_session_count 2>/dev/null || true)
    [ -n "$stored" ] || stored=0
    [ "$expected" = "$stored" ] || session_mismatches=$((session_mismatches + 1))
done <<EOF
$session_ids
EOF

if [ $((window_mismatches + session_mismatches)) -eq 0 ]; then
    pass 'window and session roll-up counts are current'
else
    warn "$window_mismatches window and $session_mismatches session roll-up count mismatch(es); run recompute-rollups.sh"
fi

printf '\n%s\n' 'Process hygiene'
long_running=0
process_rows=$(ps ax -o pid=,command= 2>/dev/null || true)
while IFS= read -r process_line; do
    case $process_line in
        *"$ROOT_DIR/scripts/"*)
            case $process_line in
                *'/doctor.sh'*) ;;
                *)
                    long_running=$((long_running + 1))
                    warn "plugin command still running:$process_line"
                    ;;
            esac
            ;;
    esac
done <<EOF
$process_rows
EOF
[ "$long_running" -eq 0 ] && pass 'no long-running plugin command found'

printf '\nSummary: %d pass, %d warning, %d failure\n' "$passes" "$warnings" "$failures"
[ "$failures" -eq 0 ]
