#!/bin/sh

set -u

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"

separator=$(printf '\034')
tab=$(printf '\t')
now=$(now_epoch)
ascii=$(global_option @agent-inbox-ascii on)

rows=$(tmux_cmd list-panes -a -F "#{session_id}${separator}#{session_name}${separator}#{window_id}${separator}#{window_index}${separator}#{window_name}${separator}#{pane_id}${separator}#{pane_index}${separator}#{@agent_inbox_state}${separator}#{@agent_inbox_attention}${separator}#{@agent_inbox_snoozed_until}${separator}#{@agent_inbox_name}${separator}#{@agent_inbox_summary}" 2>/dev/null || true)

[ -n "$rows" ] || exit 0

printf '%s\n' "$rows" | awk -F "$separator" \
    -v now="$now" \
    -v ascii="$ascii" \
    -v no_color="${TMUX_AGENT_INBOX_NO_COLOR:-0}" \
    -v collapsed_file="${TMUX_AGENT_INBOX_COLLAPSED_FILE:-}" \
    -v shortcut_file="${TMUX_AGENT_INBOX_SHORTCUT_FILE:-}" \
    -v shortcut_separator="$tab" '
    function clean(value) {
        gsub(/[[:cntrl:]]/, " ", value)
        return value
    }

    function priority(state) {
        if (state == "blocked") return 4
        if (state == "done") return 3
        if (state == "working") return 2
        if (state == "idle") return 1
        return 0
    }

    function state_for_rank(rank) {
        if (rank == 4) return "blocked"
        if (rank == 3) return "done"
        if (rank == 2) return "working"
        return "idle"
    }

    function label(rank) {
        if (rank == 4) return "BLOCKED"
        if (rank == 3) return "DONE"
        if (rank == 2) return "RUNNING"
        return "IDLE"
    }

    function symbol(rank) {
        if (rank == 4) return "!"
        if (rank == 3) return (ascii == "off" ? "✓" : "+")
        if (rank == 2) return (ascii == "off" ? "●" : "*")
        return (ascii == "off" ? "·" : "-")
    }

    function tree_symbol(target) {
        if (target in collapsed) return (ascii == "off" ? "▶" : ">")
        return (ascii == "off" ? "▼" : "v")
    }

    function colour(rank, text) {
        if (no_color == 1) return text
        if (rank == 4) return esc "[1;31m" text reset
        if (rank == 3) return esc "[1;32m" text reset
        if (rank == 2) return esc "[1;34m" text reset
        return esc "[2;37m" text reset
    }

    function shortcut_colour(text) {
        if (no_color == 1) return text
        return esc "[1;38;2;229;192;123m" text reset
    }

    function strong(text) {
        if (no_color == 1) return text
        return esc "[1;37m" text reset
    }

    function muted(text) {
        if (no_color == 1) return text
        return esc "[2;37m" text reset
    }

    function emit(kind, target, session, rank, search, display) {
        printf "%s\t%s\t%s\t%d\t%s\t%s\n", kind, target, session, rank, clean(search), display
    }

    BEGIN {
        esc = sprintf("%c", 27)
        reset = esc "[0m"
        if (collapsed_file != "") {
            while ((getline collapsed_target < collapsed_file) > 0) {
                if (collapsed_target != "") collapsed[collapsed_target] = 1
            }
            close(collapsed_file)
        }
        if (shortcut_file != "") {
            while ((getline shortcut_line < shortcut_file) > 0) {
                split(shortcut_line, shortcut_fields, shortcut_separator)
                if (shortcut_fields[1] != "" && shortcut_fields[2] != "") {
                    pane_shortcuts[shortcut_fields[2]] = shortcut_fields[1]
                }
            }
            close(shortcut_file)
        }
    }

    {
        session_id = $1
        session_name = clean($2)
        window_index = clean($4)
        window_name = clean($5)
        pane_id = $6
        pane_index = clean($7)
        state = clean($8)
        attention = clean($9)
        snoozed_until = clean($10)
        agent_name = clean($11)
        summary = clean($12)
        for (field = 13; field <= NF; field++) summary = summary " " clean($field)

        if (agent_name == "") next
        if (snoozed_until ~ /^[0-9]+$/ && snoozed_until + 0 > now) next
        if (state == "done" && attention == "seen") state = "idle"
        rank = priority(state)
        if (rank == 0) next

        if (!(session_id in session_seen)) {
            session_seen[session_id] = 1
            session_order[++session_total] = session_id
            session_names[session_id] = session_name
        }
        session_counts[session_id]++
        if (rank > session_ranks[session_id]) session_ranks[session_id] = rank
        session_status_counts[session_id, state]++

        row = ++pane_total
        pane_order[session_id, state, ++session_status_pane_total[session_id, state]] = row
        pane_ids[row] = pane_id
        pane_indexes[row] = pane_index
        pane_ranks[row] = rank
        pane_agents[row] = agent_name
        pane_summaries[row] = summary
        pane_window_indexes[row] = window_index
        pane_window_names[row] = window_name
        pane_sessions[row] = session_id
    }

    END {
        for (session_number = 1; session_number <= session_total; session_number++) {
            session_id = session_order[session_number]
            session_name = session_names[session_id]
            session_count = session_counts[session_id]
            session_rank = session_ranks[session_id]
            session_noun = (session_count == 1 ? "agent" : "agents")
            display = tree_symbol(session_id) " " strong(session_name) " " muted("· " session_count " " session_noun)
            search = session_name " project session " session_count " " session_noun
            emit("session", session_id, session_id, session_rank, search, display)
            if (session_id in collapsed) continue

            for (rank = 4; rank >= 1; rank--) {
                state = state_for_rank(rank)
                count = session_status_counts[session_id, state]
                if (count == 0) continue
                status_key = session_id ":" state
                noun = (count == 1 ? "agent" : "agents")
                display = "   " tree_symbol(status_key) " " colour(rank, label(rank)) " " muted("· " count)
                search = label(rank) " " session_name " " count " " noun
                emit("status", state, session_id, rank, search, display)
                if (status_key in collapsed) continue

                for (pane_number = 1; pane_number <= session_status_pane_total[session_id, state]; pane_number++) {
                    row = pane_order[session_id, state, pane_number]
                    shortcut_number = pane_shortcuts[pane_ids[row]]
                    if (shortcut_number == "" && shortcut_file == "" && row <= 9) shortcut_number = row
                    shortcut = (shortcut_number != "" ? shortcut_colour("[" shortcut_number "]") : "   ")
                    agent = sprintf("%-12s", pane_agents[row])
                    detail = pane_summaries[row]
                    if (detail != "") detail = "  " detail
                    location = pane_window_indexes[row] ":" pane_window_names[row]
                    display = "      " shortcut " " colour(rank, symbol(rank)) " " agent detail "  " muted(location)
                    search = label(rank) " " session_name " " location " " pane_agents[row] " " pane_summaries[row] " " pane_ids[row] " " shortcut_number
                    emit("pane", pane_ids[row], session_id, rank, search, display)
                }
            }
        }
    }
'
