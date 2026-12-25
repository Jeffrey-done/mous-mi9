#!/bin/busybox sh
# mous-mi9 v18 probe: Wi-Fi scan + modem status. No connect, no SMS, no dial.
export PATH=/bin:/sbin:/usr/bin:/usr/sbin
exec > /tmp/probe.log 2>&1
echo "=== MOUS-MI9-V18 PROBE START uptime=$(cat /proc/uptime) ==="
mount -t debugfs debugfs /sys/kernel/debug 2>/dev/null
mkdir -p /dev/disk/by-partlabel /run/dbus /var/lib/dbus /var/lib/tqftpserv
for d in /sys/class/block/*; do
  [ -f "$d/uevent" ] || continue
  pn=$(grep '^PARTNAME=' "$d/uevent" | cut -d= -f2)
  [ -n "$pn" ] && ln -sf "/dev/$(basename $d)" "/dev/disk/by-partlabel/$pn"
done
ls -la /dev/disk/by-partlabel/ | grep -E "modemst|fsg|fsc|modem|persist"
echo "=== MOUNT MODEM PARTITION (ro) ==="
mkdir -p /mnt/modem
mount -t vfat -o ro /dev/disk/by-partlabel/modem /mnt/modem && echo "modem partition mounted" || echo "MODEM MOUNT FAIL"
FW=/lib/firmware/qcom/sdm712/grus
mkdir -p $FW
for f in mba.mbn modem.mdt modem.b* adsp.mdt adsp.b* cdsp.mdt cdsp.b* venus.mdt venus.b* ipa_fws.mdt ipa_fws.b* a615_zap.mdt a615_zap.b*; do
  for src in /mnt/modem/image/$f; do [ -e "$src" ] && ln -sf "$src" $FW/; done
done
ln -sf /mnt/modem/image/modem.mdt $FW/modem.mbn
ln -sf /mnt/modem/image/wlanmdsp.mbn $FW/wlanmdsp.mbn
ln -sf /mnt/modem/image/modem_pr $FW/modem_pr
echo "=== TQFTP DIAG v15 ==="
ls -la /mnt/modem/image/wlanmdsp.mbn $FW/wlanmdsp.mbn 2>&1
ls /mnt/modem/image/ | head -40
ls /mnt/modem/image/modem_pr/ 2>/dev/null | head
cat /sys/module/firmware_class/parameters/path 2>/dev/null; echo "fw_class_path above (empty=default /lib/firmware)"
ls $FW | head -40
echo "=== ATH10K BAKED FIRMWARE (board-2/firmware-5 generated, ipa_fws from pyxis pkg) ==="
ls -la /lib/firmware/ath10k/WCN3990/hw1.0/ $FW/ipa_fws.mbn
load() { insmod /lib/modules/$1.ko && echo "loaded $1" || echo "FAIL $1"; }
echo "=== LOAD BASE MODULES (explicit order) ==="
for m in qrtr qrtr-smd qrtr-tun qcom_glink_smem qcom_common qcom_sysmon qcom_pil_info reset-qcom-pdc qcom_q6v5 gnss wwan rmnet rpmsg_ctrl qcom_bam_dmux; do load $m; done
echo "=== START rmtfs + tqftpserv ==="
# v16: patched rmtfs knows modem_fsg_oem_1/2; back them with ramdisk copies of fsg golden EFS (read-only dd, writes stay in shadow/ram)
dd if=/dev/disk/by-partlabel/fsg of=/tmp/modem_fsg_oem_1 bs=1048576 2>/dev/null; cp /tmp/modem_fsg_oem_1 /tmp/modem_fsg_oem_2
ls -l /tmp/modem_fsg_oem_1 /tmp/modem_fsg_oem_2
ln -sf /tmp/modem_fsg_oem_1 /dev/disk/by-partlabel/modem_fsg_oem_1; ln -sf /tmp/modem_fsg_oem_2 /dev/disk/by-partlabel/modem_fsg_oem_2
ln -sf modemst1 /dev/disk/by-partlabel/modem_fs1; ln -sf modemst2 /dev/disk/by-partlabel/modem_fs2; ln -sf fsg /dev/disk/by-partlabel/modem_fsg; ln -sf fsc /dev/disk/by-partlabel/modem_fsc
rmtfs -r -s -o /dev/disk/by-partlabel > /tmp/rmtfs.log 2>&1 & echo "rmtfs pid $!"
mkdir -p /var/lib/tqftpserv/readonly/firmware /var/lib/tqftpserv/readonly/cust
mount --bind /mnt/modem /var/lib/tqftpserv/readonly/firmware && echo "tqftp firmware bind mount ok" || echo "tqftp firmware BIND FAIL"
mount -o remount,bind,ro /var/lib/tqftpserv/readonly/firmware 2>/dev/null
mkdir -p /mnt/cust
if mount -t ext4 -o ro /dev/disk/by-partlabel/cust /mnt/cust 2>/dev/null; then
  mount --bind /mnt/cust /var/lib/tqftpserv/readonly/cust && echo "cust bind mount ok" || echo "cust BIND FAIL"
else echo "cust mount skipped"; fi
mount | grep tqftpserv
ls -la /var/lib/tqftpserv/readonly/
(cd /var/lib/tqftpserv && tqftpserv -d > /tmp/tqftpserv.log 2>&1 &) ; echo "tqftpserv started cwd=/var/lib/tqftpserv"
sleep 2
echo "=== LOAD PD-MAPPER (v13: WLAN PD) ==="
load qcom_pd_mapper
dmesg | grep -iE "pd.mapper|pdm|servreg" | tail -10
echo "=== LOAD REMOTEPROC DRIVERS ==="
for m in qcom_q6v5_mss qcom_q6v5_pas qcom_q6v5_adsp; do load $m; done
sleep 3
echo "=== REMOTEPROC BEFORE START ==="
for r in /sys/class/remoteproc/*; do echo "$r name=$(cat $r/name 2>/dev/null) state=$(cat $r/state 2>/dev/null) firmware=$(cat $r/firmware 2>/dev/null)"; done
echo "=== PHASE A+C: START cdsp+modem ONLY (no adsp, no venus, no IPA) ==="
for want in cdsp modem; do
  for r in /sys/class/remoteproc/*; do
    fw=$(cat $r/firmware 2>/dev/null); name=$(cat $r/name 2>/dev/null); state=$(cat $r/state 2>/dev/null)
    case "$fw" in *$want.mbn|*$want.mdt) ;; *) continue;; esac
    echo "$r name=$name state=$state firmware=$fw"
    if [ "$state" != "running" ]; then
      echo "qcom/sdm712/grus/$want.mdt" > $r/firmware && echo "firmware set $want.mdt" || echo "firmware set FAIL $want"
      echo start > $r/state && echo "started $name" || echo "start FAIL $name"
    fi
    sleep 3
    echo "$r name=$name state-after=$(cat $r/state 2>/dev/null)"
  done
done
echo "=== START MODEM (mba) ==="
echo start > /sys/class/remoteproc/remoteproc0/state && echo "modem start ok" || echo "modem start FAIL"
for i in $(seq 1 60); do qrtr-lookup 2>/dev/null | grep -q "Network Access Service" && break; sleep 2; done
echo "=== RMTFS RESTART AFTER MODEM UP (v10 timing) ==="
killall rmtfs 2>/dev/null; sleep 2
rmtfs -r -s -o /dev/disk/by-partlabel > /tmp/rmtfs2.log 2>&1 & echo "rmtfs restarted pid $!"
sleep 5
qrtr-lookup 2>&1 | head -40
echo "=== V18: LOAD IPA + rmnet up (v17 late-success combo, no adsp) ==="
load ipa; sleep 5; ip link set rmnet_ipa0 up 2>&1; ip link show rmnet_ipa0 2>/dev/null | head -3
crash_count() { dmesg | grep -ci 'remoteproc.*crash'; }
echo "=== V18 IDLE WAIT 600s before registration (crash record every 60s) ==="
_elapsed=0
while [ $_elapsed -lt 600 ]; do
  echo "idle +${_elapsed}s uptime=$(cat /proc/uptime) crashes=$(crash_count)"
  sleep 60; _elapsed=$((_elapsed+60))
done
echo "idle done uptime=$(cat /proc/uptime) crashes=$(crash_count)"
echo "=== REGISTRATION LOOP v18 (after 600s idle, IPA up, no adsp) ==="
reg_state() { qmicli -d qrtr://0 --nas-get-serving-system 2>/dev/null | grep -i "Registration state"; }
REGISTERED=0
for attempt in 1 2 3 4; do
  echo "--- reg attempt $attempt uptime=$(cat /proc/uptime) crashes=$(dmesg | grep -ci 'remoteproc.*crash')"
  REG=$(reg_state); echo "reg now: $REG"
  echo "$REG" | grep -qi "'registered'" && { REGISTERED=1; break; }
  qmicli -d qrtr://0 --uim-get-card-status > /tmp/card.txt 2>&1
  grep -v -i -E "iccid|imsi" /tmp/card.txt | head -30
  if grep -q "Primary GW:.*doesn't exist" /tmp/card.txt; then
    SIMSLOT=$(awk '/^Slot \[/{s=$2} /Card state: .present./{gsub(/[^0-9]/,"",s); print s; exit}' /tmp/card.txt)
    echo "no Primary GW; SIM present slot=$SIMSLOT"
    if [ "$SIMSLOT" = "2" ]; then
      qmicli -d qrtr://0 --uim-switch-slot=2 2>&1 | head -5
      sleep 5
      qmicli -d qrtr://0 --uim-get-card-status > /tmp/card.txt 2>&1
    fi
    AID=$(awk '/Application type:.*usim/{f=1} f&&/^[[:space:]]*[0-9A-F]{2}:/{gsub(/[[:space:]]/,""); print; exit}' /tmp/card.txt)
    echo "USIM AID=$AID"
    [ -n "$AID" ] && qmicli -d qrtr://0 --uim-change-provisioning-session="slot=1,activate=yes,session-type=primary-gw-provisioning,aid=$AID" 2>&1 | head -5
    sleep 5
  else
    echo "Primary GW exists"
  fi
  qmicli -d qrtr://0 --dms-get-operating-mode 2>&1 | head -5
  qmicli -d qrtr://0 --dms-set-operating-mode=online 2>&1 | head -5
  for i in $(seq 1 10); do
    sleep 5
    REG=$(reg_state); echo "attempt $attempt check $i: $REG"
    echo "$REG" | grep -qi "'registered'" && { REGISTERED=1; break; }
  done
  [ "$REGISTERED" = "1" ] && break
  echo "attempt $attempt not registered; checking fallback (mode/provisioning)"
  qmicli -d qrtr://0 --dms-get-operating-mode 2>&1 | head -5
done
echo "REGISTERED=$REGISTERED"
qmicli -d qrtr://0 --nas-get-serving-system 2>&1 | head -30
qmicli -d qrtr://0 --nas-get-signal-strength 2>&1 | head -20
for i in $(seq 1 30); do qrtr-lookup 2>/dev/null | grep -qE "^ *69 " && break; sleep 2; done
echo "WLFW wait done uptime=$(cat /proc/uptime)"
echo "WLFW service check:"; qrtr-lookup 2>&1 | grep -E "^ *69 |WLAN|wlan" || echo "no WLFW(69) service yet"
qmicli -d qrtr://0 --dms-get-operating-mode 2>&1 | head -10
qmicli -d qrtr://0 --nas-get-serving-system 2>&1 | head -30
echo "=== V18 REGISTERED STABILITY MONITOR 300s ==="
fatal_tail() { dmesg | grep -iE 'fatal error|IPA Assert|sensor.*dog|dog_virtual' | tail -6; }
monitor() {
  echo "--- MONITOR $1 for $2s start uptime=$(cat /proc/uptime) crashes=$(crash_count)"
  _elapsed=0
  while [ $_elapsed -lt $2 ]; do
    sleep 20; _elapsed=$((_elapsed+20))
    echo "monitor $1 +${_elapsed}s uptime=$(cat /proc/uptime) crashes=$(crash_count) reg: $(reg_state)"
  done
  echo "--- MONITOR $1 END crashes=$(crash_count) reg: $(reg_state)"; fatal_tail
  for r in /sys/class/remoteproc/*; do echo "$r name=$(cat $r/name 2>/dev/null) state=$(cat $r/state 2>/dev/null)"; done
}
monitor "V18-registered-stability" 300
echo "=== V18 FINAL REG STATE ==="
echo "reg: $(reg_state)"
qmicli -d qrtr://0 --nas-get-serving-system 2>&1 | head -25
qmicli -d qrtr://0 --dms-get-operating-mode 2>&1 | head -5
echo "=== WWAN DEVICES ==="
ls -la /dev/wwan* 2>/dev/null; ls /sys/class/wwan/ 2>/dev/null; ls /sys/class/net/
echo "=== REMOTEPROC AFTER START ==="
for r in /sys/class/remoteproc/*; do echo "$r name=$(cat $r/name 2>/dev/null) state=$(cat $r/state 2>/dev/null) firmware=$(cat $r/firmware 2>/dev/null)"; done
echo "=== QRTR LOOKUP (after rproc) ==="
qrtr-lookup 2>&1 | head -60
echo "=== ATH10K PRE: QRTR WLAN SERVICE ==="
qrtr-lookup 2>&1 | grep -i -E "wlan|wifi|msa" || echo "no wlan qrtr service"
ls -la /sys/bus/platform/devices/ | grep -i -E "wifi|18800000"
echo "=== LOAD ATH10K ==="
for m in rfkill cfg80211 libarc4 mac80211 ath ath10k_core ath10k_snoc; do load $m; done
for i in $(seq 1 45); do ls /sys/class/net/ | grep -q wlan && break; sleep 1; done
echo "=== ATH10K DMESG ==="
dmesg | grep -i -E "ath10k|wlan|msa|qmi.*wlan|firmware.*wlan" | tail -60
ls /sys/kernel/debug/ath10k/ 2>/dev/null; ls -la /sys/bus/platform/devices/18800000.wifi/ 2>/dev/null | head -20
readlink /sys/bus/platform/devices/18800000.wifi/driver 2>/dev/null || echo "wifi device NO DRIVER BOUND"
echo "=== DEFERRED DEVICES ==="
cat /sys/kernel/debug/devices_deferred 2>/dev/null || echo "no devices_deferred"
echo "=== NET INTERFACES ==="
ip link
echo "=== WIFI SCAN ==="
WLAN=$(ls /sys/class/net/ | grep -m1 wlan)
if [ -n "$WLAN" ]; then
  ip link set "$WLAN" up; sleep 2
  iw dev "$WLAN" info
  iw dev "$WLAN" scan 2>&1 | grep -E "^(BSS|	signal:|	SSID:|	freq:)" | head -60
else
  echo "NO WLAN INTERFACE"
fi
echo "=== QMI VIA QRTR ==="
qmicli -d qrtr://0 --dms-get-operating-mode 2>&1 | head -20
qmicli -d qrtr://0 --nas-get-serving-system 2>&1 | head -40
qmicli -d qrtr://0 --nas-get-signal-strength 2>&1 | head -20
qmicli -d qrtr://0 --uim-get-card-status 2>&1 | grep -v -i -E "iccid|imsi" | head -40
echo "=== SMS/WMS SERVICE PRECHECK (no send, no read content) ==="
qrtr-lookup 2>&1 | grep -E "^ *5 " || echo "WMS service(5) NOT in qrtr table"
qmicli -d qrtr://0 --wms-get-message-protocol 2>&1 | head -10
echo "=== QRTR FULL TABLE ==="
qrtr-lookup 2>&1
echo "=== TQFTP FULL LOG ==="
cat /tmp/tqftpserv.log 2>/dev/null | head -100
echo "=== MODEMMANAGER ==="
dbus-uuidgen > /var/lib/dbus/machine-id 2>/dev/null
mkdir -p /run/dbus
dbus-daemon --system --fork 2>&1 && echo "dbus-daemon started" || echo "dbus-daemon FAIL"
sleep 1
ls -la /run/dbus/
ModemManager --debug > /tmp/mm.log 2>&1 & echo "ModemManager pid $!"
for i in $(seq 1 30); do mmcli -L 2>/dev/null | grep -q Modem && break; sleep 1; done
mmcli -L 2>&1
mmcli -m 0 2>&1 | grep -v -i -E "imei|imsi|iccid|equipment|device id|own numbers" | head -80
if mmcli -L 2>/dev/null | grep -q Modem; then
  echo "=== MM ENABLE ATTEMPT ==="
  mmcli -m 0 --enable 2>&1 | head -10
  sleep 10
  mmcli -m 0 2>&1 | grep -v -i -E "imei|imsi|iccid|equipment|device id|own numbers" | head -60
fi
echo "=== MM LOG TAIL ==="
tail -40 /tmp/mm.log 2>/dev/null
echo "=== RMTFS/TQFTP LOGS ==="
tail -20 /tmp/rmtfs.log /tmp/tqftpserv.log 2>/dev/null
echo "=== DMESG FILTERED ==="
dmesg | grep -i -E "ath10k|wlan|remoteproc|q6v5|modem|qrtr|rmtfs|firmware|deferred" | tail -120
echo "=== DMESG FULL TAIL 200 ==="
dmesg | tail -200
echo "=== MOUS-MI9-V18 PROBE DONE ==="
