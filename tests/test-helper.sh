#!/bin/sh

set -eu

TEST_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
ROOT_DIR=$(CDPATH='' cd -- "$TEST_DIR/.." && pwd)
export ROOT_DIR
TEST_NAME=${TEST_NAME:-test}
TEST_SOCKET="agent-inbox-${TEST_NAME}-$$"
export TMUX_AGENT_INBOX_SOCKET=$TEST_SOCKET

cleanup_test_server() {
    tmux -L "$TEST_SOCKET" kill-server >/dev/null 2>&1 || true
}

trap cleanup_test_server EXIT INT TERM HUP

start_test_server() {
    tmux -L "$TEST_SOCKET" -f /dev/null new-session -d -s "${1:-main}" -n "${2:-work}" 'sleep 120'
}

tmux_test() {
    tmux -L "$TEST_SOCKET" "$@"
}

pane_opt() {
    tmux_test show-option -pqv -t "$1" "$2" 2>/dev/null || true
}

assert_eq() {
    expected=$1
    actual=$2
    message=$3
    if [ "$expected" != "$actual" ]; then
        printf 'FAIL: %s\n  expected: <%s>\n  actual:   <%s>\n' "$message" "$expected" "$actual" >&2
        exit 1
    fi
}

assert_contains() {
    haystack=$1
    needle=$2
    message=$3
    case $haystack in
        *"$needle"*) ;;
        *)
            printf 'FAIL: %s\n  missing: <%s>\n  in:      <%s>\n' "$message" "$needle" "$haystack" >&2
            exit 1
            ;;
    esac
}

pass() {
    printf 'PASS: %s\n' "$1"
}
