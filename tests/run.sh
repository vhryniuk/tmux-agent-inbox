#!/bin/sh

set -eu

TEST_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)

for test_script in \
    event-state.sh \
    adversarial-values.sh \
    visible-done.sh \
    rollups.sh \
    status-summary.sh \
    notifications.sh \
    dashboard-format.sh \
    dashboard-groups.sh \
    dashboard-fzf.sh \
    focus-seen.sh \
    next-switch.sh \
    plugin-idempotence.sh \
    doctor.sh \
    process-cleanup.sh \
    adapters.sh
do
    "$TEST_DIR/$test_script"
done

printf '\nAll tests passed.\n'
