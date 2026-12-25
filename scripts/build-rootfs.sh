#!/bin/bash
set -eu
cd "$(dirname "$0")"
R=rootfs
# strip ALARM base
rm -rf $R/boot/* $R/usr/lib/firmware $R/usr/lib/modules $R/usr/share/locale $R/usr/share/man $R/usr/share/vim $R/usr/share/i18n $R/usr/share/doc $R/usr/share/info $R/var/cache/pacman/pkg/*
mkdir -p $R/usr/lib/firmware $R/usr/lib/modules
# kernel modules full set
cp -a kernel-full/usr/lib/modules/7.3.7-sdm670 $R/usr/lib/modules/
# firmware verified combo
cp -a ../stage1/initramfs-v18/lib/firmware/ath10k $R/usr/lib/firmware/
cp -a ../stage1/initramfs-v18/lib/firmware/regulatory.db* $R/usr/lib/firmware/ 2>/dev/null || true
mkdir -p $R/usr/lib/firmware/qcom/sdm712/grus
cp -a ../stage1/initramfs-v18/lib/firmware/qcom/sdm712/grus/* $R/usr/lib/firmware/qcom/sdm712/grus/
# modem stack musl in /opt/mous-mi9
mkdir -p $R/opt/mous-mi9/bin $R/opt/mous-mi9/lib $R/opt/mous-mi9/libexec
cp -a ../stage1/initramfs-v18/usr/lib/*.so* $R/opt/mous-mi9/lib/ 2>/dev/null || true
cp -a ../stage1/initramfs-v18/usr/lib/ModemManager $R/opt/mous-mi9/lib/ 2>/dev/null || true
cp -a ../stage1/initramfs-v18/lib/ld-musl-aarch64.so.1 $R/opt/mous-mi9/lib/
cp -a ../stage1/initramfs-v18/usr/libexec/qmi-proxy $R/opt/mous-mi9/libexec/
# wrappers for musl binaries
for b in qmicli qrtr-lookup qrtr-cfg tqftpserv mmcli; do
  cp -a ../stage1/initramfs-v18/usr/bin/$b $R/opt/mous-mi9/bin/$b.real 2>/dev/null || cp -a ../stage1/initramfs-v18/usr/sbin/$b $R/opt/mous-mi9/bin/$b.real
  printf '#!/bin/sh\nexec /opt/mous-mi9/lib/ld-musl-aarch64.so.1 --library-path /opt/mous-mi9/lib /opt/mous-mi9/bin/%s.real "$@"\n' "$b" > $R/opt/mous-mi9/bin/$b
  chmod +x $R/opt/mous-mi9/bin/$b
done
cp -a ../stage1/initramfs-v18/usr/sbin/ModemManager $R/opt/mous-mi9/bin/ModemManager.real
cp -a ../stage1/initramfs-v18/usr/sbin/iw $R/opt/mous-mi9/bin/iw.real
for b in ModemManager iw; do
  printf '#!/bin/sh\nexec /opt/mous-mi9/lib/ld-musl-aarch64.so.1 --library-path /opt/mous-mi9/lib /opt/mous-mi9/bin/%s.real "$@"\n' "$b" > $R/opt/mous-mi9/bin/$b
  chmod +x $R/opt/mous-mi9/bin/$b
done
cp -a ../stage1/initramfs-v18/usr/bin/rmtfs $R/opt/mous-mi9/bin/rmtfs
chmod +x $R/opt/mous-mi9/bin/*
ln -sf /opt/mous-mi9/bin/mmcli $R/usr/local/bin/mmcli
ln -sf /opt/mous-mi9/bin/qmicli $R/usr/local/bin/qmicli
# dbus policy for MM (Arch dbus)
mkdir -p $R/usr/share/dbus-1/system.d $R/usr/share/dbus-1/system-services
cp -a ../stage1/initramfs-v18/usr/share/dbus-1/system.d/org.freedesktop.ModemManager1.conf $R/usr/share/dbus-1/system.d/ 2>/dev/null || true
ls ../stage1/initramfs-v18/usr/share/dbus-1/system-services/ 2>/dev/null | head
# binaries
mkdir -p $R/usr/local/bin $R/etc/mihomo $R/var/lib/magpie $R/var/lib/tailscale $R/var/lib/docker
install -m755 dl/magpie-cli-linux-arm64 $R/usr/local/bin/magpie
gzip -dc dl/mihomo.gz > $R/usr/local/bin/mihomo; chmod 755 $R/usr/local/bin/mihomo
tar -xzf dl/tailscale.tgz -C /tmp --wildcards '*/tailscale' '*/tailscaled' 2>/dev/null || tar -xzf dl/tailscale.tgz -C /tmp
find /tmp -maxdepth 2 -name tailscale -o -maxdepth 2 -name tailscaled | head
cp -a $(find /tmp -maxdepth 2 -name tailscale | head -1) $R/usr/local/bin/tailscale
cp -a $(find /tmp -maxdepth 2 -name tailscaled | head -1) $R/usr/local/bin/tailscaled
chmod 755 $R/usr/local/bin/tailscale $R/usr/local/bin/tailscaled
tar -xzf dl/docker.tgz -C $R/usr/local/bin --strip-components=1
chmod 755 $R/usr/local/bin/docker* $R/usr/local/bin/containerd* $R/usr/local/bin/runc $R/usr/local/bin/ctr 2>/dev/null || true
# overlay
cp -a overlay/. $R/
# hostname, enable units (symlinks)
mkdir -p $R/etc/systemd/system/multi-user.target.wants $R/etc/systemd/system/sysinit.target.wants
for u in mous-mi9-modem mous-mi9-register mous-mi9-wifi mous-mi9-usb-gadget mous-mi9-charge-limit mous-mi9-sms-forward mous-mi9-firstboot ModemManager mihomo tailscaled magpie docker systemd-networkd systemd-resolved sshd; do
  [ -f $R/etc/systemd/system/$u.service ] || [ -f $R/usr/lib/systemd/system/$u.service ] && ln -sf /etc/systemd/system/$u.service $R/etc/systemd/system/multi-user.target.wants/$u.service 2>/dev/null || true
done
# fix wants links for units in /usr/lib
for u in systemd-networkd systemd-resolved sshd; do ln -sf /usr/lib/systemd/system/$u.service $R/etc/systemd/system/multi-user.target.wants/$u.service; done
ln -sf /run/systemd/resolve/stub-resolv.conf $R/etc/resolv.conf
# root ssh key placeholder: inject mous pubkey for rescue login (public key only)
mkdir -p $R/root/.ssh; chmod 700 $R/root/.ssh
cp ${SSH_PUBKEY:-./id_ed25519.pub} $R/root/.ssh/authorized_keys; chmod 600 $R/root/.ssh/authorized_keys
# getty autologin tty1 repair screen
mkdir -p $R/etc/systemd/system/getty@tty1.service.d
printf '[Service]\nExecStart=\nExecStart=-/sbin/agetty --autologin root --noclear %%I $TERM\n' > $R/etc/systemd/system/getty@tty1.service.d/autologin.conf
du -sh $R; ls $R/usr/local/bin/
