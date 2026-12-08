#!/bin/bash
set -euo pipefail

# Ensure the script is run with sudo or as root
if [ "$EUID" -ne 0 ]; then
  echo "[-] Please run this script with sudo: sudo ./setup_workstation.sh"
  exit 1
fi

# The non-root user who invoked sudo (falls back to $USER if run directly as root)
TARGET_USER="${SUDO_USER:-$USER}"
DATE_STAMP="$(date +%F_%H-%M-%S)"
REBOOT_DELAY=15

echo "[+] Target user: $TARGET_USER"

# =====================================================
# Part 1: PAM limits for AI/ML workloads
# =====================================================
LIMITS_FILE="/etc/security/limits.conf"
LIMITS_BACKUP="/etc/security/limits.conf.bak.ai-reset.${DATE_STAMP}"

echo "[+] Creating a backup of old $LIMITS_FILE at $LIMITS_BACKUP..."
if [ -f "$LIMITS_FILE" ]; then
  cp "$LIMITS_FILE" "$LIMITS_BACKUP"
fi

echo "[+] Writing clean, optimized PAM limits for AI/Unsloth workloads..."
cat << 'EOF' > "$LIMITS_FILE"
# /etc/security/limits.conf
#
# Optimized for local AI / ML workstation (Unsloth, PyTorch, Triton, CUDA)
# Format: <domain> <type> <item> <value>

# Increase open file descriptors for heavy parallel data loaders
*               soft    nofile          65536
*               hard    nofile          65536

# Increase max user processes for parallel training threads
*               soft    nproc           65536
*               hard    nproc           65536

# Unlimited memory locking for CUDA/pinned memory (critical for Unsloth)
*               soft    memlock         unlimited
*               hard    memlock         unlimited
EOF

echo "[✔] limits.conf written:"
cat "$LIMITS_FILE"

# =====================================================
# Part 2: Serial port access for USB devices
# =====================================================

# 1. Add user to 'dialout' group
echo "[+] Adding $TARGET_USER to the dialout group..."
usermod -a -G dialout "$TARGET_USER"

# 2. Stop and disable ModemManager
echo "[+] Stopping and disabling ModemManager..."
systemctl stop ModemManager || echo "[!] ModemManager not running/present; skipping"
systemctl disable ModemManager || echo "[!] Could not disable ModemManager; skipping"

# 3. Create a universal udev rule for ttyUSB and ttyACM ports
UDEV_RULE="/etc/udev/rules.d/99-tty-permissions.rules"
echo "[+] Writing udev rule to $UDEV_RULE..."
if [ -f "$UDEV_RULE" ]; then
  cp "$UDEV_RULE" "${UDEV_RULE}.bak.${DATE_STAMP}"
  echo "[+] Existing udev rule backed up."
fi
cat << 'EOF' > "$UDEV_RULE"
KERNEL=="ttyUSB[0-9]*", MODE="0666"
KERNEL=="ttyACM[0-9]*", MODE="0666"
EOF

# 4. Reload udev rules
echo "[+] Reloading udev rules..."
udevadm control --reload-rules
udevadm trigger

echo ""
echo "=================================================="
echo "Done! Rebooting in $REBOOT_DELAY seconds..."
echo "(Press Ctrl+C now to cancel the reboot.)"
echo "=================================================="

sleep "$REBOOT_DELAY"
reboot
