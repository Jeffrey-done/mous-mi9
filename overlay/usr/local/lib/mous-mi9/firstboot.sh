#!/bin/bash
set -eu
exec >>/var/log/mous-mi9-firstboot.log 2>&1
echo "firstboot $(date -Is)"
# expand rootfs to userdata partition
ROOTDEV=$(findmnt -no SOURCE /)
resize2fs "$ROOTDEV" || true
systemd-machine-id-setup || true
ssh-keygen -A || true
# lock default alarm account; root key-only (authorized_keys injected before flash or via USB rescue)
passwd -l alarm 2>/dev/null || true
touch /var/lib/mous-mi9/firstboot.done
