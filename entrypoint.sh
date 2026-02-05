#!/bin/bash
set -e

# ==========================================
# CONFIGURATION VARIABLES
# ==========================================
DATA_DIR="/data"
SSH_HOST_KEYS_DIR="/etc/ssh"
CORO_DATA_DIR="/etc/corosync/qnetd"
LOCK_FILE="$DATA_DIR/SSH_DISABLED"

echo "[INFO] Starting entrypoint script..."

# ==========================================
# 1. SSH & SECURITY MANAGEMENT
# ==========================================
if [ -f "$LOCK_FILE" ]; then
    # --------------------------------------
    # SECURE MODE (PRODUCTION)
    # --------------------------------------
    echo "[INFO] Lock file found ($LOCK_FILE)."
    echo "[INFO] SSH Service will NOT start (Secure Mode)."
    
    # Preventive cleanup: ensure SSH/AutoLock configs are not loaded
    rm -f /etc/supervisor/conf.d/sshd.conf
    rm -f /etc/supervisor/conf.d/autolock.conf
    
    # Required to avoid errors if directory doesn't exist
    mkdir -p /var/run/sshd

else
    # --------------------------------------
    # SETUP MODE (INSTALLATION)
    # --------------------------------------
    echo "[WARN] No lock file found."
    echo "[WARN] SSH Service WILL start (Setup Mode)."
    echo "       -> SSH will automatically disable after successful cluster connection."
    
    # 1. Enable temporary services (SSH + AutoLock)
    # Copy .disabled configs to .conf so Supervisor picks them up
    cp /etc/supervisor/conf.d/sshd.conf.disabled /etc/supervisor/conf.d/sshd.conf
    cp /etc/supervisor/conf.d/autolock.conf.disabled /etc/supervisor/conf.d/autolock.conf
    echo "[INFO] Auto-lock monitoring enabled."

    # 2. Configure root password
    if [ -n "$ROOT_PASSWORD" ]; then
        echo "root:$ROOT_PASSWORD" | chpasswd 2>/dev/null
        echo "[INFO] Root password set."
    else
        echo "[WARN] SSH enabled but no ROOT_PASSWORD set! Access might be impossible."
    fi

    # 3. SSH host keys persistence
    # Prevent SSH fingerprint from changing on each container restart
    echo "[INFO] Checking SSH host keys..."
    mkdir -p "$DATA_DIR/ssh"
    KEY_TYPES=(rsa ecdsa ed25519)
    MISSING_KEYS=0

    for type in "${KEY_TYPES[@]}"; do
        key_file="ssh_host_${type}_key"
        if [ -f "$DATA_DIR/ssh/$key_file" ]; then
            cp "$DATA_DIR/ssh/$key_file"* "$SSH_HOST_KEYS_DIR/"
            chmod 600 "$SSH_HOST_KEYS_DIR/$key_file"
            chmod 644 "$SSH_HOST_KEYS_DIR/$key_file.pub"
        else
            MISSING_KEYS=1
        fi
    done

    # If keys are missing, generate and backup them
    if [ $MISSING_KEYS -eq 1 ]; then
        echo "[INFO] Generating new SSH host keys..."
        ssh-keygen -A
        cp "$SSH_HOST_KEYS_DIR"/ssh_host_*_key* "$DATA_DIR/ssh/"
        echo "[INFO] New keys backed up to $DATA_DIR/ssh"
    fi

    # SSH permissions (ONCE, AFTER THE LOOP)
    chmod 700 /root/.ssh 2>/dev/null || true
    chmod 600 /root/.ssh/authorized_keys 2>/dev/null || true

    # Create runtime directory required by SSHd
    mkdir -p /var/run/sshd

fi

# ==========================================
# 2. COROSYNC / QNETD PERSISTENCE
# ==========================================
echo "[INFO] Checking Corosync QNetd data..."
mkdir -p "$DATA_DIR/corosync"

# Legacy migration: if system directory exists and is not a symlink
if [ -d "$CORO_DATA_DIR" ] && [ ! -L "$CORO_DATA_DIR" ]; then
    # If persistent volume is empty, copy default config
    if [ ! "$(ls -A "$DATA_DIR/corosync" 2>/dev/null)" ]; then
         echo "[INFO] Moving default config to persistent storage..."
         cp -r "$CORO_DATA_DIR/"* "$DATA_DIR/corosync/" 2>/dev/null || true
    fi
    # Remove system directory to make way for symlink
    rm -rf "$CORO_DATA_DIR"
fi

# Create symlink (force overwrite if necessary)
ln -sfn "$DATA_DIR/corosync" "$CORO_DATA_DIR"
echo "[INFO] Linked $CORO_DATA_DIR -> $DATA_DIR/corosync"

# Initialize NSS database (if empty)
if [ ! -f "$CORO_DATA_DIR/nssdb/cert9.db" ]; then
    echo "[INFO] Initializing new QNetd NSS database..."
    corosync-qnetd-certutil -i
fi

# Permissions: coroqnetd user must have access to its data
chown -R coroqnetd:coroqnetd "$DATA_DIR/corosync"
echo "[INFO] Creating runtime directory for QNetd..."
mkdir -p /var/run/corosync-qnetd
chown coroqnetd:coroqnetd /var/run/corosync-qnetd


# ==========================================
# 3. START SERVICE MANAGER
# ==========================================
echo "[INFO] Starting Supervisor..."
# Supervisor loads /etc/supervisor/conf.d/*.conf
# Depending on mode (Setup or Secure), sshd.conf will be present or not
exec /usr/bin/supervisord -c /etc/supervisor/supervisord.conf
