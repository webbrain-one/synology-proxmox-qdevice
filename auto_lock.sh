#!/bin/bash
set -e

LOCK_FILE="/data/SSH_DISABLED"
DETECTION_COUNT=0
WAIT_SECONDS=${AUTO_LOCK_WAIT:-120}
DETECTION_THRESHOLD=${AUTO_LOCK_THRESHOLD:-3}


if [ -f "$LOCK_FILE" ]; then
    echo "[AUTOLOCK] Lock file present. Exiting."
    exit 0
fi

echo "[AUTOLOCK] Monitoring QNetd status for active cluster connection..."

while true; do
    if corosync-qnetd-tool -l 2>/dev/null | grep -q "Cluster "; then
        DETECTION_COUNT=$((DETECTION_COUNT + 1))
        echo "[AUTOLOCK] 🚨 Cluster detected ($DETECTION_COUNT/$DETECTION_THRESHOLD)"
        
        if [ $DETECTION_COUNT -ge $DETECTION_THRESHOLD ]; then
            echo "[AUTOLOCK] Waiting ${WAIT_SECONDS}s before locking..."
            sleep $WAIT_SECONDS
            
            # Final verification
            if corosync-qnetd-tool -l 2>/dev/null | grep -q "Cluster "; then
                echo "[AUTOLOCK] Locking system now."
                touch "$LOCK_FILE"
                echo "[AUTOLOCK] File $LOCK_FILE created."
                
                # Graceful stop with timeout
                supervisorctl stop sshd || true
                sleep 2
                
                rm -f /etc/supervisor/conf.d/sshd.conf
                echo "[AUTOLOCK] System secured. SSH is OFF. Bye!"
                exit 0
            else
                echo "[AUTOLOCK] Cluster lost during wait. Resetting counter."
                DETECTION_COUNT=0
            fi
        fi
    else
        # Reset if cluster is no longer detected
        if [ $DETECTION_COUNT -gt 0 ]; then
            echo "[AUTOLOCK] Cluster connection lost. Resetting counter."
            DETECTION_COUNT=0
        fi
    fi
    
    sleep 10
done
