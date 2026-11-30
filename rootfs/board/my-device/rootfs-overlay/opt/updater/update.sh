#!/busybox-static sh
#
# update.sh - stage 2 of the updater.
#
# Runs as PID 1 from tmpfs after update-and-init has pivoted into it.
# The old rootfs is mounted at /old and is not needed after this point.
#
# Usage:   update.sh /home/player/UPDATE.tar.gz
#
# Update archive layout:
#   boot.img     Android boot image, written to the SD card at BOOT_SEEK
#   rootfs.tar   Buildroot rootfs, streamed straight onto the root partition
#
# Failure model:
#   abort  = failure BEFORE the wipe. System is untouched; the update-request is cleared so we don't loop.
#   die    = failure AFTER the wipe. Flag is kept, so the next boot retries.

# ---- configuration -----------------------------------------------------------
ROOTDEV=/dev/mmcblk0p1                 # root partition (gets wiped and rewritten)
DATADEV=/dev/mmcblk0p2                 # partition holding UPDATE.tar.gz
BOOTDEV=/dev/mmcblk0                   # raw device the boot.img is written to
BOOT_SEEK=172032                       # boot.img offset, in 512-byte sectors
FLAG=etc/player-flags/update-request   # flag file, relative to the root partition

UPDATE="$1"
LOG=/tmp/update.log
P2_MOUNTED=0

# ---- environment setup -------------------------------------------------------
B=/busybox-static
$B mkdir -p /bin && $B --install -s /bin
export PATH=/bin

mount --move /old/proc /proc
mount --move /old/sys  /sys
mount --move /old/dev  /dev

# fd 3 is the live serial console; everything else goes to the log file.
mkdir -p /tmp
: > "$LOG"
exec 3>/dev/tty1
exec >>"$LOG" 2>&1

# ---- helpers -----------------------------------------------------------------

# Log to the log file and the live console.
log() {
    echo "[update] $*"
    echo "[update] $*" >&3
}

# Replay the log into dmesg. On failure, also save it next to the tarball.
# Then unmount and reboot.
finish() {   # $1 = exit status
    sync
    while IFS= read -r line; do
        echo "update: $line" > /dev/kmsg
    done < "$LOG"

    if [ "$1" -ne 0 ]; then
        if [ "$P2_MOUNTED" = 1 ] && cp "$LOG" "$UPDATE.log"; then
            echo "update: log saved to $UPDATE.log" > /dev/kmsg
        else
            echo "update: could not save log file" > /dev/kmsg
        fi
    fi

    sync
    cd /
    umount /newroot 2>/dev/null
    umount /home/player 2>/dev/null
    exec reboot -f
}

abort() {
    log "ABORT (before wipe, system untouched): $1"
    rm -f "/old/$FLAG"                 # /old is still mounted at every abort
    finish 1
}

die() {
    log "FAILED (after wipe, will retry next boot): $1"
    finish 1
}

# Delete everything in $1 except the entry named $2.
wipe_except() {
    for f in $(ls -A "$1"); do
        [ "$f" = "$2" ] || rm -rf "$1/$f"
    done
}

# ---- pre-flight checks (nothing destructive) ---------------------------------
log "stage 2 started, update file: '$UPDATE'"
[ -n "$UPDATE" ] || abort "no update path given"

mkdir -p /home/player /newroot
mount $DATADEV /home/player || abort "can't mount $DATADEV"
P2_MOUNTED=1
[ -e "$UPDATE" ] || abort "update file not found"

gzip -t "$UPDATE" || abort "archive is corrupt"

tar -tzf "$UPDATE" | grep -qx rootfs.tar || abort "archive has no rootfs.tar"

# boot.img is small, so hold it in RAM until the rootfs is safely written.
tar -xzOf "$UPDATE" boot.img > /tmp/boot.img || abort "archive has no boot.img"
[ -s /tmp/boot.img ] || abort "boot.img is empty"
BOOT_SZ=$(stat -c %s /tmp/boot.img)
log "pre-flight OK (boot.img is $BOOT_SZ bytes)"

umount /old || abort "old root busy"
log "old root unmounted"

# ---- POINT OF NO RETURN ------------------------------------------------------
mount $ROOTDEV /newroot || die "can't mount $ROOTDEV"
cd /newroot || die "can't cd to /newroot"

# Wipe the old rootfs, keeping only what lets a power-cut boot retry the update:
#   sbin/update-and-init, opt/updater/, etc/player-flags/update-request
log "wiping old rootfs"
for f in $(ls -A); do
    case "$f" in
        sbin|opt|etc|lost+found) ;;
        *) rm -rf "$f" ;;
    esac
done
wipe_except sbin update-and-init
wipe_except opt  updater
wipe_except etc  player-flags
wipe_except etc/player-flags update-request

# Stream rootfs.tar out of the archive directly into the root partition.
# Nothing is staged in RAM or on disk.
log "extracting rootfs.tar"
tar -xzOf "$UPDATE" rootfs.tar | tar -xpf - -C /newroot || die "extract failed"
sync

# Write the kernel last, so a half-finished update never has a new kernel
# paired with an old rootfs. Then read it back and compare.
log "writing boot.img at sector $BOOT_SEEK"
dd if=/tmp/boot.img of=$BOOTDEV bs=512 seek=$BOOT_SEEK conv=fsync || die "boot.img write failed"
sync
dd if=$BOOTDEV bs=512 skip=$BOOT_SEEK count=$(( (BOOT_SZ + 511) / 512 )) 2>/dev/null \
    | head -c "$BOOT_SZ" | cmp - /tmp/boot.img || die "boot.img readback mismatch"

# Success: clear the flag and delete the tarball so it can't re-trigger.
rm -f "/newroot/$FLAG" "$UPDATE"
log "update complete"
finish 0
