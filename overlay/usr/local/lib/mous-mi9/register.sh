#!/bin/bash
# Wait idle 600s after modem-up, then slot provisioning + online (v18 verified).
set -u
exec >>/var/log/mous-mi9-register.log 2>&1
QMICLI=/opt/mous-mi9/bin/qmicli
IDLE=${MOUS_MI9_IDLE:-600}
stamp=$(cat /var/lib/mous-mi9/modem-up.stamp 2>/dev/null || echo 0)
now=$(date +%s); wait=$((stamp + IDLE - now))
if [ "$wait" -gt 0 ]; then echo "idle wait ${wait}s"; sleep "$wait"; fi
reg_state() { $QMICLI -d qrtr://0 --nas-get-serving-system 2>/dev/null | grep -i "Registration state"; }
for attempt in 1 2 3 4 5 6; do
  echo "--- attempt $attempt $(date -Is)"
  reg_state | grep -qi "'registered'" && { echo REGISTERED; exit 0; }
  $QMICLI -d qrtr://0 --uim-get-card-status > /tmp/card.txt 2>&1
  if grep -q "Primary GW:.*doesn't exist" /tmp/card.txt; then
    SIMSLOT=$(awk '/^Slot \[/{s=$2} /Card state: .present./{gsub(/[^0-9]/,"",s); print s; exit}' /tmp/card.txt)
    echo "SIM present slot=$SIMSLOT"
    if [ "$SIMSLOT" = "2" ]; then $QMICLI -d qrtr://0 --uim-switch-slot=2; sleep 5; $QMICLI -d qrtr://0 --uim-get-card-status > /tmp/card.txt 2>&1; fi
    AID=$(awk '/Application type:.*usim/{f=1} f&&/^[[:space:]]*[0-9A-F]{2}:/{gsub(/[[:space:]]/,""); print; exit}' /tmp/card.txt)
    [ -n "$AID" ] && $QMICLI -d qrtr://0 --uim-change-provisioning-session="slot=1,activate=yes,session-type=primary-gw-provisioning,aid=$AID"
    sleep 5
  fi
  $QMICLI -d qrtr://0 --dms-set-operating-mode=online || true
  for i in $(seq 1 12); do sleep 5; reg_state | grep -qi "'registered'" && { echo REGISTERED; systemctl start mous-mi9-wifi.service ModemManager.service 2>/dev/null || true; exit 0; }; done
  sleep 30
done
echo "REGISTRATION FAILED after retries"; exit 1
