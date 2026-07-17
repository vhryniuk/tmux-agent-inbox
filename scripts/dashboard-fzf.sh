#!/bin/sh

set -u

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"

fzf_bin=${TMUX_AGENT_INBOX_FZF_BIN:-fzf}
if ! command -v "$fzf_bin" >/dev/null 2>&1; then
    tmux_cmd display-message 'agent inbox: fzf is not available; set dashboard mode to native'
    exit 1
fi

shell_quote() {
    printf "'"
    printf '%s' "$1" | sed "s/'/'\\\\''/g"
    printf "'"
}

state_dir=$(mktemp -d "${TMPDIR:-/tmp}/tmux-agent-inbox.XXXXXX") || {
    tmux_cmd display-message 'agent inbox: could not create temporary dashboard state'
    exit 1
}
cleanup() {
    rm -rf "$state_dir"
}
trap cleanup EXIT HUP INT TERM
TMUX_AGENT_INBOX_COLLAPSED_FILE="$state_dir/collapsed"
TMUX_AGENT_INBOX_SHORTCUT_FILE="$state_dir/shortcuts"
export TMUX_AGENT_INBOX_COLLAPSED_FILE TMUX_AGENT_INBOX_SHORTCUT_FILE
: >"$TMUX_AGENT_INBOX_COLLAPSED_FILE"
origin_pane=$(tmux_cmd display-message -p '#{pane_id}' 2>/dev/null || true)

tab=$(printf '\t')
initial_data="$state_dir/initial-data"
"$SCRIPT_DIR/dashboard-data.sh" >"$initial_data"
awk -F "$tab" -v separator="$tab" '
    $1 == "pane" && count < 9 {
        count++
        print count separator $2 separator $3
    }
' "$initial_data" >"$TMUX_AGENT_INBOX_SHORTCUT_FILE"

preview_script=$(shell_quote "$SCRIPT_DIR/dashboard-preview.sh")
toggle_script=$(shell_quote "$SCRIPT_DIR/dashboard-toggle-group.sh")
jump_script=$(shell_quote "$SCRIPT_DIR/dashboard-jump-number.sh")
data_script=$(shell_quote "$SCRIPT_DIR/dashboard-data.sh")
preview_command="$preview_script {1} {2} {3}"
group_binding="tab:execute-silent($toggle_script {1} {2} {3})+reload($data_script)"

hotkey_color=$(printf '\033[38;2;125;211;167m')
shortcut_color=$(printf '\033[38;2;229;192;123m')
total_counter_color=$(printf '\033[38;2;237;243;239m')
blocked_counter_color=$(printf '\033[38;2;255;123;114m')
done_counter_color=$(printf '\033[38;2;126;231;135m')
working_counter_color=$(printf '\033[38;2;121;192;255m')
idle_counter_color=$(printf '\033[38;2;120;135;127m')
header_color=$(printf '\033[38;2;154;168;161m')
color_text() {
    printf '%s%s%s' "$1" "$2" "$header_color"
}
color_hotkey() {
    color_text "$hotkey_color" "$1"
}
color_shortcut() {
    color_text "$shortcut_color" "$1"
}

if [ "$(global_option @agent-inbox-ascii on)" = off ]; then
    done_summary_icon='✓'
    working_summary_icon='●'
    idle_summary_icon='·'
else
    done_summary_icon='+'
    working_summary_icon='*'
    idle_summary_icon='-'
fi

modern_input=no
if "$fzf_bin" --help 2>/dev/null | grep -q -- '--no-input'; then
    modern_input=yes
fi

if [ "$(global_option @agent-inbox-ascii on)" = off ]; then
    pointer='▶'
else
    pointer='>'
fi

run_fzf() {
    if [ "$modern_input" = yes ]; then
        FZF_DEFAULT_OPTS='' FZF_DEFAULT_OPTS_FILE='' "$fzf_bin" --no-input "$@"
    else
        # Older fzf versions keep the input visible; f still releases number
        # keys for numeric queries, while current versions start input-free.
        FZF_DEFAULT_OPTS='' "$fzf_bin" "$@"
    fi
}

remove_shortcut() {
    removed_pane=$1
    next_shortcuts="$state_dir/shortcuts.next"
    awk -F "$tab" -v pane="$removed_pane" '$2 != pane { print }' \
        "$TMUX_AGENT_INBOX_SHORTCUT_FILE" >"$next_shortcuts" &&
        mv "$next_shortcuts" "$TMUX_AGENT_INBOX_SHORTCUT_FILE"
}

confirm_kill_agent() {
    kill_target=$1
    kill_agent=$(tmux_cmd display-message -p -t "$kill_target" '#{@agent_inbox_name}' 2>/dev/null || true)
    [ -n "$kill_agent" ] || return 1
    kill_session=$(tmux_cmd display-message -p -t "$kill_target" '#{session_name}' 2>/dev/null || true)
    kill_location=$(tmux_cmd display-message -p -t "$kill_target" '#{window_index}:#{window_name}' 2>/dev/null || true)
    kill_agent=$(printf '%s' "$kill_agent" | tr '\r\n\t' '   ')
    kill_session=$(printf '%s' "$kill_session" | tr '\r\n\t' '   ')
    kill_location=$(printf '%s' "$kill_location" | tr '\r\n\t' '   ')
    confirm_header=$(printf 'Kill %s in %s / %s?\n\nCancel is selected by default · Down then Enter to kill · y kill · Esc cancel' \
        "$kill_agent" "$kill_session" "$kill_location")
    danger_color=$(printf '\033[38;2;255;123;114m')
    reset_color=$(printf '\033[0m')
    confirm_result=$(
        printf 'cancel\tCancel\nkill\t%sKill agent pane%s\n' "$danger_color" "$reset_color" |
            run_fzf \
                --ansi \
                --delimiter="$tab" \
                --with-nth=2.. \
                --no-sort \
                --no-multi \
                --layout=reverse \
                --height='40%' \
                --border=rounded \
                --info=hidden \
                --prompt='Confirm > ' \
                --pointer="$pointer" \
                --header="$confirm_header" \
                --expect=y \
                --color='dark,bg:#0d1512,bg+:#26352f,fg:#c6d0ca,fg+:#edf3ef,pointer:#ff7b72,prompt:#ff7b72,border:#42534c,header:#9aa8a1'
    ) || return 1

    confirm_key=$(printf '%s\n' "$confirm_result" | sed -n '1p')
    confirm_selection=$(printf '%s\n' "$confirm_result" | sed -n '2p')
    confirm_action=$(printf '%s\n' "$confirm_selection" | awk -F "$tab" '{ print $1 }')
    [ "$confirm_key" = y ] || [ "$confirm_action" = kill ]
}

record_action_error() {
    action_notice=$(printf '%s' "$1" | tr '\r\n\t' '   ')
    [ -n "$action_notice" ] || action_notice='tmux operation failed'
}

selection_cwd() {
    cwd_kind=$1
    cwd_target=$2
    cwd_session=$3
    cwd=
    if [ "$cwd_kind" = pane ]; then
        cwd=$(tmux_cmd display-message -p -t "$cwd_target" '#{pane_current_path}' 2>/dev/null || true)
    else
        case $cwd_session in
            '$'[0-9]*) cwd=$(tmux_cmd display-message -p -t "$cwd_session" '#{pane_current_path}' 2>/dev/null || true) ;;
        esac
    fi
    if [ -z "$cwd" ] && [ -n "$origin_pane" ]; then
        cwd=$(tmux_cmd display-message -p -t "$origin_pane" '#{pane_current_path}' 2>/dev/null || true)
    fi
    printf '%s\n' "$cwd"
}

create_session() {
    create_kind=$1
    create_target=$2
    create_session_id=$3
    create_prompt_result=$(
        printf 'create\tCreate session with this name\n' |
            FZF_DEFAULT_OPTS='' FZF_DEFAULT_OPTS_FILE='' "$fzf_bin" \
                --disabled \
                --print-query \
                --delimiter="$tab" \
                --with-nth=2.. \
                --no-sort \
                --no-multi \
                --layout=reverse \
                --height='40%' \
                --border=rounded \
                --info=hidden \
                --prompt='Session name > ' \
                --pointer="$pointer" \
                --header='Type a new tmux session name · Enter create · Esc cancel' \
                --color='dark,bg:#0d1512,bg+:#26352f,fg:#c6d0ca,fg+:#edf3ef,pointer:#7dd3a7,prompt:#7dd3a7,border:#42534c,header:#9aa8a1'
    ) || return 1

    create_name=$(printf '%s\n' "$create_prompt_result" | sed -n '1p')
    if [ -z "$create_name" ]; then
        action_notice='Session name cannot be empty'
        return 1
    fi

    create_cwd=$(selection_cwd "$create_kind" "$create_target" "$create_session_id")
    action_error_file="$state_dir/action-error"
    : >"$action_error_file"
    if [ -n "$create_cwd" ]; then
        if ! new_session_id=$(tmux_cmd new-session -d -P -F '#{session_id}' -s "$create_name" -c "$create_cwd" 2>"$action_error_file"); then
            record_action_error "$(cat "$action_error_file")"
            return 1
        fi
    elif ! new_session_id=$(tmux_cmd new-session -d -P -F '#{session_id}' -s "$create_name" 2>"$action_error_file"); then
        record_action_error "$(cat "$action_error_file")"
        return 1
    fi

    if ! tmux_cmd switch-client -t "$new_session_id" 2>"$action_error_file"; then
        record_action_error "$(cat "$action_error_file")"
        return 1
    fi
    return 0
}

create_window() {
    create_kind=$1
    create_target=$2
    create_session_id=$3
    case $create_session_id in
        '$'[0-9]*) ;;
        *) action_notice='Select a project, status, or agent before creating a window'; return 1 ;;
    esac

    create_cwd=$(selection_cwd "$create_kind" "$create_target" "$create_session_id")
    action_error_file="$state_dir/action-error"
    : >"$action_error_file"
    if [ -n "$create_cwd" ]; then
        if ! new_window_id=$(tmux_cmd new-window -d -P -F '#{window_id}' -t "${create_session_id}:" -c "$create_cwd" 2>"$action_error_file"); then
            record_action_error "$(cat "$action_error_file")"
            return 1
        fi
    elif ! new_window_id=$(tmux_cmd new-window -d -P -F '#{window_id}' -t "${create_session_id}:" 2>"$action_error_file"); then
        record_action_error "$(cat "$action_error_file")"
        return 1
    fi

    if ! tmux_cmd select-window -t "$new_window_id" 2>"$action_error_file" ||
            ! tmux_cmd switch-client -t "$create_session_id" 2>"$action_error_file"; then
        record_action_error "$(cat "$action_error_file")"
        return 1
    fi
    return 0
}

action_notice=
while :; do
    current_data="$state_dir/current-data"
    "$SCRIPT_DIR/dashboard-data.sh" >"$current_data"
    summary_counts=$(awk -F "$tab" '
        $1 == "pane" {
            total++
            counts[$4]++
        }
        END {
            printf "%d %d %d %d %d", total, counts[4], counts[3], counts[2], counts[1]
        }
    ' "$current_data")
    # The summary contains only integer counts generated by awk.
    # shellcheck disable=SC2086
    set -- $summary_counts
    agent_total=${1:-0}
    blocked_total=${2:-0}
    done_total=${3:-0}
    working_total=${4:-0}
    idle_total=${5:-0}
    if [ "$agent_total" -eq 0 ]; then
        printf 'empty\t-\t-\t0\tno tracked agents new session\t   No tracked agents · press s to create a session\n' >"$current_data"
    fi

    number_bindings=''
    shortcut_keys=''
    shortcut_count=0
    shortcuts_contiguous=yes
    expected_shortcut=1
    while IFS=$tab read -r number _pane _session; do
        case $number in [1-9]) ;; *) continue ;; esac
        binding="$number:execute-silent($jump_script $number)+abort"
        if [ -n "$number_bindings" ]; then
            number_bindings="$number_bindings,$binding"
            shortcut_keys="$shortcut_keys,$number"
        else
            number_bindings=$binding
            shortcut_keys=$number
        fi
        [ "$number" -eq "$expected_shortcut" ] || shortcuts_contiguous=no
        expected_shortcut=$((expected_shortcut + 1))
        shortcut_count=$((shortcut_count + 1))
    done <"$TMUX_AGENT_INBOX_SHORTCUT_FILE"

    mode_keys=f,s,w,x
    quick_hint='no numbered agents'
    if [ -n "$shortcut_keys" ]; then
        mode_keys="$shortcut_keys,f,s,w,x"
        if [ "$shortcut_count" -eq 1 ]; then
            quick_hint="$(color_shortcut "$shortcut_keys") jump"
        elif [ "$shortcuts_contiguous" = yes ]; then
            quick_hint="$(color_shortcut "1-$shortcut_count") jump"
        else
            quick_hint="$(color_shortcut "$shortcut_keys") jump"
        fi
    fi

    agent_noun=agents
    [ "$agent_total" -eq 1 ] && agent_noun=agent
    agent_summary=$(printf '%s %s  ·  %s Blocked %s  ·  %s Done %s  ·  %s Running %s  ·  %s Idle %s' \
        "$(color_text "$total_counter_color" "$agent_total")" "$agent_noun" \
        "$(color_text "$blocked_counter_color" '!')" "$(color_text "$blocked_counter_color" "$blocked_total")" \
        "$(color_text "$done_counter_color" "$done_summary_icon")" "$(color_text "$done_counter_color" "$done_total")" \
        "$(color_text "$working_counter_color" "$working_summary_icon")" "$(color_text "$working_counter_color" "$working_total")" \
        "$(color_text "$idle_counter_color" "$idle_summary_icon")" "$(color_text "$idle_counter_color" "$idle_total")")
    notice_header=
    if [ -n "$action_notice" ]; then
        notice_header=$(printf '%s%s%s\n\n' "$blocked_counter_color" "$action_notice" "$header_color")
        action_notice=
    fi
    navigation_header=$(printf '%s%s · %s open · %s search · %s new session · %s new window\n%s collapse group · %s kill · %s close\n\n%s' \
        "$notice_header" "$quick_hint" "$(color_hotkey Enter)" "$(color_hotkey f)" \
        "$(color_hotkey s)" "$(color_hotkey w)" "$(color_hotkey Tab)" \
        "$(color_hotkey x)" "$(color_hotkey Esc)" "$agent_summary")
    search_header=$(printf 'Search · type a status, agent, location, or summary · %s return · %s close\n\n%s' \
        "$(color_hotkey Ctrl-G)" "$(color_hotkey Esc)" "$agent_summary")
    if [ "$modern_input" = yes ]; then
        search_binding="f:show-input+change-prompt(Search > )+change-header($search_header)+unbind($mode_keys)"
        navigation_binding="ctrl-g:hide-input+clear-query+change-header($navigation_header)+rebind($mode_keys)"
    else
        search_binding="f:change-prompt(Search > )+change-header($search_header)+unbind($mode_keys)"
        navigation_binding="ctrl-g:clear-query+change-header($navigation_header)+rebind($mode_keys)"
    fi
    all_bindings=$group_binding
    [ -n "$number_bindings" ] && all_bindings="$all_bindings,$number_bindings"
    all_bindings="$all_bindings,$search_binding,$navigation_binding"

    fzf_result=$(
        run_fzf \
            --ansi \
            --delimiter="$tab" \
            --with-nth=6.. \
            --no-sort \
            --no-multi \
            --cycle \
            --layout=reverse \
            --info=inline \
            --prompt='Search > ' \
            --pointer="$pointer" \
            --header="$navigation_header" \
            --expect=x,s,w \
            --bind="$all_bindings" \
            --preview="$preview_command" \
            --preview-window='right,48%,border-left,wrap' \
            --color='dark,bg:#0d1512,bg+:#26352f,fg:#c6d0ca,fg+:#edf3ef,hl:#e5c07b,hl+:#f0c674,pointer:#7dd3a7,info:#78877f,prompt:#7dd3a7,border:#42534c,header:#9aa8a1' \
            <"$current_data"
    ) || exit 0

    pressed_key=$(printf '%s\n' "$fzf_result" | sed -n '1p')
    selection=$(printf '%s\n' "$fzf_result" | sed -n '2p')
    if [ -n "$selection" ]; then
        IFS=$tab read -r kind target session_id _priority _search _display <<EOF
$selection
EOF
    else
        case $pressed_key in
            s|w) kind=empty; target=-; session_id=- ;;
            *) exit 0 ;;
        esac
    fi

    case $pressed_key in
        s)
            if create_session "$kind" "$target" "$session_id"; then
                break
            fi
            continue
            ;;
        w)
            if create_window "$kind" "$target" "$session_id"; then
                break
            fi
            continue
            ;;
        x)
            if [ "$kind" = pane ] && confirm_kill_agent "$target"; then
                if tmux_cmd kill-pane -t "$target" 2>/dev/null; then
                    remove_shortcut "$target"
                else
                    action_notice='Could not kill the selected agent pane'
                fi
            fi
            continue
            ;;
    esac

    case $kind in
        status)
            "$SCRIPT_DIR/dashboard-toggle-group.sh" "$kind" "$target" "$session_id"
            ;;
        pane)
            tmux_cmd select-window -t "$target" 2>/dev/null || exit 0
            tmux_cmd select-pane -t "$target" 2>/dev/null || exit 0
            tmux_cmd switch-client -t "$session_id" 2>/dev/null || exit 0
            "$SCRIPT_DIR/mark-seen.sh" "$target"
            break
            ;;
        session)
            tmux_cmd switch-client -t "$target" 2>/dev/null || exit 0
            break
            ;;
    esac
done
