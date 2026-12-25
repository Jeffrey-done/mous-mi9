#!/bin/bash
set -u
exec >>/var/log/mous-mi9-wifi.log 2>&1
echo "=== wifi-up $(date -Is) ==="
for i in $(seq 1 60); do /opt/mous-mi9/bin/qrtr-lookup 2>/dev/null | grep -qE "^ *69 " && break; sleep 2; done
for m in rfkill cfg80211 libarc4 mac80211 ath ath10k_core ath10k_snoc; do modprobe "$m" 2>/dev/null || true; done
for i in $(seq 1 45); do ls /sys/class/net/ | grep -q wlan && break; sleep 1; done
WLAN=$(ls /sys/class/net/ | grep -m1 wlan || true)
[ -n "$WLAN" ] && ip link set "$WLAN" up && echo "wlan up: $WLAN" || echo "NO WLAN INTERFACE"
