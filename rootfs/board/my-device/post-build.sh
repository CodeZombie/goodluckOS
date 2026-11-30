#!/bin/sh
set -e

TARGET_DIR=$1
ROOTFS_DIR=".."
INITTAB="${TARGET_DIR}/etc/inittab"

# Add USB serial gadget console if it doesn't already exist
if ! grep -q "^::respawn:/usr/sbin/ttyGS0-getty" "$INITTAB"; then
    echo "" >> "$INITTAB"
    echo "# USB Gadget Serial Getty Launcher" >> "$INITTAB"
    # we launch getty on ttyGS0 through a script because our `ttyGS0-getty` script can
    # check to see if /dev/ttyGS0 even exists before trying to put getty on it.
    # This prevents getty from spamming the console with `file not found` errors every second.
    echo "::respawn:/usr/sbin/ttyGS0-getty" >> "$INITTAB"
fi

# Disable default getty on tty1
sed -i 's/^tty1::respawn/#tty1::respawn/' "${INITTAB}"

# Modify the triggerhappy init.d script so that it runs as root instead of 'nobody'
sed -i 's/ --user nobody//' "$TARGET_DIR"/etc/init.d/S*triggerhappy

# Move triggerhappy daemon launch way later in the boot process.
# It behaves badly when it's too early.
if [ -f "$TARGET_DIR/etc/init.d/S10triggerhappy" ]; then
    mv ${TARGET_DIR}/etc/init.d/S10triggerhappy ${TARGET_DIR}/etc/init.d/S99triggerhappy
fi

mkdir -p ${TARGET_DIR}/etc/player-flags


# tar the `./home` folder up and place it in /usr/share/home.tar.gz
tar -czvf ${TARGET_DIR}/usr/share/home.tar.gz -C ${ROOTFS_DIR}/board/my-device/home .
