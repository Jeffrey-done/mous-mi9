#!/bin/bash
# mous-mi9 modem bring-up: verified v18 sequence (no adsp, idle handled by register service)
set -u
exec >>/var/log/mous-mi9-modem.log 2>&1
echo "=== modem-up $(date -Is) uptime=$(cut -d' ' -f1 /proc/uptime) ==="
mkdir -p /dev/disk/by-partlabel /run/dbus /var/lib/tqftpserv/readonly/firmware /var/lib/tqftpserv/readonly/cust /mnt/modem /mnt/cust
# udev normally makes by-partlabel; ensure links exist
for d in /sys/class/block/*; do
  [ -f "$d/uevent" ] || continue
  pn=$(grep '^PARTNAME=' "$d/uevent" | cut -d= -f2)
  [ -n "$pn" ] && ln -sf "/dev/$(basename $d)" "/dev/disk/by-partlabel/$pn"
done
mountpoint -q /mnt/modem || mount -t vfat -o ro /dev/disk/by-partlabel/modem /mnt/modem
FW=/usr/lib/firmware/qcom/sdm712/grus
mkdir -p "$FW"
for f in mba.mbn modem.mdt modem.b* cdsp.mdt cdsp.b* venus.mdt venus.b* a615_zap.mdt a615_zap.b*; do
  for src in /mnt/modem/image/$f; do [ -e "$src" ] && ln -sf "$src" "$FW/"; done
done
ln -sf /mnt/modem/image/modem.mdt "$FW/modem.mbn"
ln -sf /mnt/modem/image/wlanmdsp.mbn "$FW/wlanmdsp.mbn"
ln -sf /mnt/modem/image/modem_pr "$FW/modem_pr"
# adsp intentionally NOT started (sensor dog crash loop, headless needs no sensors/audio)
for m in qrtr qrtr-smd qrtr-tun qcom_glink_smem qcom_common qcom_sysmon qcom_pil_info reset-qcom-pdc qcom_q6v5 gnss wwan rmnet rpmsg_ctrl qcom_bam_dmux qcom_pd_mapper; do
  modprobe "$m" 2>/dev/null || insmod "/usr/lib/modules/$(uname -r)/kernel/drivers/$m.ko" 2>/dev/null || echo "module $m load failed (may be builtin)"
done
# rmtfs patched build: modem_fsg_oem_1/2 backed by copies of fsg (writes stay in shadow)
mkdir -p /var/lib/mous-mi9
[ -f /var/lib/mous-mi9/modem_fsg_oem_1 ] || dd if=/dev/disk/by-partlabel/fsg of=/var/lib/mous-mi9/modem_fsg_oem_1 bs=1048576 2>/dev/null
[ -f /var/lib/mous-mi9/modem_fsg_oem_2 ] || cp /var/lib/mous-mi9/modem_fsg_oem_1 /var/lib/mous-mi9/modem_fsg_oem_2
ln -sf /var/lib/mous-mi9/modem_fsg_oem_1 /dev/disk/by-partlabel/modem_fsg_oem_1
ln -sf /var/lib/mous-mi9/modem_fsg_oem_2 /dev/disk/by-partlabel/modem_fsg_oem_2
ln -sf modemst1 /dev/disk/by-partlabel/modem_fs1; ln -sf modemst2 /dev/disk/by-partlabel/modem_fs2
ln -sf fsg /dev/disk/by-partlabel/modem_fsg; ln -sf fsc /dev/disk/by-partlabel/modem_fsc
systemctl start mous-mi9-rmtfs.service mous-mi9-tqftpserv.service || true
for m in qcom_q6v5_mss qcom_q6v5_pas; do modprobe "$m" 2>/dev/null || true; done
sleep 3
for want in cdsp modem; do
  for r in /sys/class/remoteproc/*; do
    fw=$(cat "$r/firmware" 2>/dev/null); state=$(cat "$r/state" 2>/dev/null)
    case "$fw" in *$want.mbn|*$want.mdt) ;; *) continue;; esac
    if [ "$state" != "running" ]; then
      echo "qcom/sdm712/grus/$want.mdt" > "$r/firmware" || true
      echo start > "$r/state" || echo "start FAIL $want"
    fi
    sleep 3
  done
done
# modem (mba) is remoteproc0 on grus
[ -e /sys/class/remoteproc/remoteproc0/state ] && echo start > /sys/class/remoteproc/remoteproc0/state 2>/dev/null || true
for i in $(seq 1 60); do /opt/mous-mi9/bin/qrtr-lookup 2>/dev/null | grep -q "Network Access Service" && break; sleep 2; done
# rmtfs restart after modem up (v10 timing)
systemctl restart mous-mi9-rmtfs.service || true
sleep 5
modprobe ipa 2>/dev/null || true
sleep 5
ip link set rmnet_ipa0 up 2>/dev/null || true
date +%s > /var/lib/mous-mi9/modem-up.stamp
echo "=== modem-up done $(date -Is) ==="
