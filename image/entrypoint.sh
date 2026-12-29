#!/usr/bin/env bash
set -euo pipefail

VARIANT="${1:?Missing VARIANT argument}"
OUT_IMG="/out/goodluck_base_${VARIANT}.img"

truncate -s 1G "$OUT_IMG"
parted -a optimal -s "$OUT_IMG" \
  mklabel msdos \
  mkpart primary ext4 128MiB 512MiB \
  mkpart primary fat32 512MiB 100%

dd if=/dev/zero of="$OUT_IMG" bs=512 skip=1 seek=1 count=262143 conv=notrunc
dd if="/staging/android_boot_${VARIANT}.img" of="$OUT_IMG" bs=512 seek=172032 conv=notrunc

guestfish -a "$OUT_IMG" <<EOF
run
mkfs-opts ext4 /dev/sda1 label:linux
mount /dev/sda1 /
tar-in /staging/rootfs.tar /
umount /
EOF

guestfish -a "$OUT_IMG" <<EOF
run
mkfs-opts vfat /dev/sda2 label:HOME
mount /dev/sda2 /
tar-in /staging/home.tar /
umount /
EOF
