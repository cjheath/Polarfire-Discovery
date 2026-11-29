#!/bin/sh
# load_overlay.sh loads a device tree overlay into the running kernel through configfs, and lists the UIO devices. Run it as root on the board.
#
#   load_overlay.sh hub.dtbo [name]       name is the overlay's folder in configfs (default: hub)
#   rmdir /sys/kernel/config/device-tree/overlays/hub     unloads it
set -e
dtbo=$1
name=${2:-hub}
grep -q " /sys/kernel/config " /proc/mounts || mount -t configfs none /sys/kernel/config
mkdir /sys/kernel/config/device-tree/overlays/$name
cat "$dtbo" >/sys/kernel/config/device-tree/overlays/$name/dtbo
echo "overlay $name: $(cat /sys/kernel/config/device-tree/overlays/$name/status)"
for u in /sys/class/uio/uio*; do echo "$(basename "$u"): $(cat "$u/name")"; done
