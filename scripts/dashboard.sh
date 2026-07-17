#!/bin/sh

set -u

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"

"$SCRIPT_DIR/recompute-rollups.sh"

has_agent=no
names=$(tmux_cmd list-panes -a -F '#{@agent_inbox_name}' 2>/dev/null || true)
while IFS= read -r name; do
    if [ -n "$name" ]; then
        has_agent=yes
        break
    fi
done <<EOF
$names
EOF

print_native_dashboard() {
    if [ "$has_agent" != yes ]; then
        tmux_cmd display-message 'agent inbox: no tracked agents'
        return 0
    fi

    ascii=$(global_option @agent-inbox-ascii on)
    if [ "$ascii" = off ]; then
        blocked_icon='!'
        done_icon='✓'
        working_icon='●'
        idle_icon='·'
    else
        blocked_icon='!'
        done_icon='+'
        working_icon='*'
        idle_icon='-'
    fi

    pane_icon="#{?#{==:#{@agent_inbox_state},blocked},#[fg=colour203,bold]${blocked_icon},#{?#{==:#{@agent_inbox_state},done},#[fg=colour114,bold]${done_icon},#{?#{==:#{@agent_inbox_state},working},#[fg=colour75,bold]${working_icon},#[fg=colour244]${idle_icon}}}}#[default]"
    window_icon="#{?#{==:#{@agent_inbox_window_state},blocked},#[fg=colour203,bold]${blocked_icon},#{?#{==:#{@agent_inbox_window_state},done},#[fg=colour114,bold]${done_icon},#{?#{==:#{@agent_inbox_window_state},working},#[fg=colour75,bold]${working_icon},#[fg=colour244]${idle_icon}}}}#[default]"
    session_icon="#{?#{==:#{@agent_inbox_session_state},blocked},#[fg=colour203,bold]${blocked_icon},#{?#{==:#{@agent_inbox_session_state},done},#[fg=colour114,bold]${done_icon},#{?#{==:#{@agent_inbox_session_state},working},#[fg=colour75,bold]${working_icon},#[fg=colour244]${idle_icon}}}}#[default]"
    pane_label='#{?#{==:#{@agent_inbox_state},blocked},#[fg=colour203,bold][BLOCKED],#{?#{==:#{@agent_inbox_state},done},#[fg=colour114,bold][DONE],#{?#{==:#{@agent_inbox_state},working},#[fg=colour75,bold][RUNNING],#[fg=colour244][IDLE]}}}#[default]'

    pane_row="${pane_icon} ${pane_label} #[bold]#{@agent_inbox_name}#[default]  #[fg=colour245]#{session_name}:#{window_index}.#{pane_index}#{?#{@agent_inbox_summary},  #{@agent_inbox_summary},}#[default]"
    window_row="${window_icon} #{window_index}:#{window_name} #[fg=colour245](#{@agent_inbox_window_count} agents)#[default]"
    session_row="${session_icon} #{session_name} #[fg=colour245](#{@agent_inbox_session_count} agents)#[default]"
    row_format="#{?pane_format,${pane_row},#{?window_format,${window_row},${session_row}}}"
    row_filter='#{?pane_format,#{@agent_inbox_name},#{?window_format,#{@agent_inbox_window_count},#{@agent_inbox_session_count}}}'

    if [ "${TMUX_AGENT_INBOX_PRINT_DASHBOARD:-}" = 1 ]; then
        printf 'FILTER=%s\nFORMAT=%s\n' "$row_filter" "$row_format"
        return 0
    fi

    tmux_cmd choose-tree -Z -f "$row_filter" -F "$row_format"
}

if [ "${TMUX_AGENT_INBOX_PRINT_FZF:-}" = 1 ]; then
    "$SCRIPT_DIR/dashboard-data.sh"
    exit 0
fi

case ${1:-} in
    --native) dashboard_mode=native ;;
    --fzf) dashboard_mode=fzf ;;
    '') dashboard_mode=$(global_option @agent-inbox-dashboard auto) ;;
    *) tmux_cmd display-message "agent inbox: unknown dashboard mode: $1"; exit 1 ;;
esac

if [ "${TMUX_AGENT_INBOX_PRINT_DASHBOARD:-}" = 1 ]; then
    print_native_dashboard
    exit 0
fi

case $dashboard_mode in
    native)
        print_native_dashboard
        ;;
    auto|fzf)
        fzf_candidate=${TMUX_AGENT_INBOX_FZF_BIN:-fzf}
        fzf_bin=$(command -v "$fzf_candidate" 2>/dev/null || true)
        if [ -z "$fzf_bin" ]; then
            if [ "$dashboard_mode" = fzf ]; then
                tmux_cmd display-message 'agent inbox: fzf dashboard requested but fzf is not installed'
                exit 1
            fi
            print_native_dashboard
            exit 0
        fi

        set -- display-popup -E -w '92%' -h '85%' -T 'Agent inbox' \
            -e "TMUX_AGENT_INBOX_FZF_BIN=$fzf_bin" \
            -e "TMUX_BIN=$TMUX_BIN"
        if [ -n "${TMUX_AGENT_INBOX_SOCKET:-}" ]; then
            set -- "$@" -e "TMUX_AGENT_INBOX_SOCKET=$TMUX_AGENT_INBOX_SOCKET"
        fi
        tmux_cmd "$@" "$SCRIPT_DIR/dashboard-fzf.sh"
        ;;
    *)
        tmux_cmd display-message "agent inbox: invalid @agent-inbox-dashboard value: $dashboard_mode"
        exit 1
        ;;
esac
