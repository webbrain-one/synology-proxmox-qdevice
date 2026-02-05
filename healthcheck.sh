#!/bin/bash
set -e

# Check that qnetd is responding
if ! corosync-qnetd-tool -s > /dev/null 2>&1; then
    echo "ERROR: Corosync QNetd is not responding."
    exit 1
fi

# If in locked mode, verify at least one cluster is connected
if [ -f "/data/SSH_DISABLED" ]; then
    if ! corosync-qnetd-tool -l > /dev/null 2>&1; then
        echo "WARN: System locked but unable to query cluster status."
        # Don't fail as this can be temporary (nodes rebooting)
    fi
fi

# Verify that the process is actually running
if ! pgrep -x corosync-qnetd > /dev/null; then
    echo "ERROR: corosync-qnetd process not found."
    exit 1
fi

exit 0
