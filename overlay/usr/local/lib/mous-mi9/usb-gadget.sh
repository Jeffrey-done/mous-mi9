#!/bin/bash
# Rescue USB ethernet gadget 172.16.42.1 (ECM), same as stage1
set -u
modprobe libcomposite 2>/dev/null; modprobe usb_f_ecm 2>/dev/null; modprobe u_ether 2>/dev/null
mountpoint -q /sys/kernel/config || mount -t configfs configfs /sys/kernel/config
G=/sys/kernel/config/usb_gadget/mous-mi9
mkdir -p "$G" "$G/strings/0x409" "$G/configs/c.1/strings/0x409" "$G/functions/ecm.usb0"
echo 0x18d1 > "$G/idVendor"; echo 0x4ee7 > "$G/idProduct"
echo mous-mi9 > "$G/strings/0x409/product"; echo mous > "$G/strings/0x409/manufacturer"
echo "ECM" > "$G/configs/c.1/strings/0x409/configuration"
ln -sf "$G/functions/ecm.usb0" "$G/configs/c.1/" 2>/dev/null || true
UDC=$(ls /sys/class/udc | head -1)
[ -n "$UDC" ] && echo "$UDC" > "$G/UDC"
for i in $(seq 1 20); do ip link show usb0 >/dev/null 2>&1 && break; sleep 1; done
ip addr add 172.16.42.1/24 dev usb0 2>/dev/null || true
ip link set usb0 up 2>/dev/null || true
