#!/bin/bash
# Try limit charge to 80% via power_supply nodes (node availability unverified on mainline)
for ps in /sys/class/power_supply/*; do
  [ -e "$ps/charge_control_end_threshold" ] && echo 80 > "$ps/charge_control_end_threshold" && echo "charge limit 80 set on $ps"
  [ -e "$ps/charge_control_start_threshold" ] && echo 75 > "$ps/charge_control_start_threshold" || true
done
ls /sys/class/power_supply/ 2>/dev/null || echo "no power_supply nodes"
