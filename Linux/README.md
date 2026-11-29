# Linux on the Discovery Kit

This folder fetches Microchip's prebuilt Linux image and [FPGA](../Acronyms.md#fpga) job for the PolarFire [SoC](../Acronyms.md#soc) Discovery
Kit, writes the image to a [microSD](../Acronyms.md#microsd) card, and opens the serial console. Run `make` here to list the
targets, and set up [Libero](../Acronyms.md#libero) and the programmer first (see [`../Libero/README.md`](../Libero/README.md)).

## What has been tested

A board has booted the **[Buildroot](../Acronyms.md#buildroot) image** (`LINUX=built`, Linux 6.18) from a microSD card, with the base design
that `../Board/` builds, and it joined a [LAN](../Acronyms.md#lan) by [DHCP](../Acronyms.md#dhcp) and accepted an [SSH](../Acronyms.md#ssh) login. The apps in `../Apps` (the hub tests, the
DSP tests and the DMA streaming tests) run on this image, through the UIO devices that the overlays in `../Apps` load. Nothing else here has run on a board yet:
the prebuilt [Yocto](../Acronyms.md#yocto) image (`LINUX=prebuilt`, the default of the fetch targets) and Microchip's prebuilt jobs are
untested. The section [Building the newest Linux](#building-the-newest-linux) is the tested route.

## How the board boots Linux

1. The FPGA job holds the fabric design and the [HSS](../Acronyms.md#hss) (Hart Software Services), the boot loader that
   runs on the chip's first core. `make program` writes it to the chip's Flash.
2. At power-up the HSS looks for a Linux payload on the microSD card (J17) and starts it.
3. Linux brings up the [MSS](../Acronyms.md#mss) peripherals (serial port, Ethernet and so on) through the device tree
   that comes with the image.

The [AN5165](../Acronyms.md#an5165) design in `AN5165.hdl/` has no HSS and no MSS set-up, so the board does not boot Linux
while it holds that design. Program the job from this folder to run Linux, and program the AN5165
design again to go back to the demo. Each change uses one of the Flash's 1000 programming cycles
(see `../Libero/README.md`, Protect the Flash).

## Board settings

Leave the jumpers at their defaults (J45 and J46 at 3.3 V, J47 for USB-C power, J49 at 5 V): they set power and
voltages only (Discovery Kit User Guide, Table 2-1). No jumper or switch chooses the boot source. The chip
stores the boot mode, and the programmed job sets it to 1 (boot the HSS from [eNVM](../Acronyms.md#envm)).

## Steps

```
make fetch-job        # Microchip's job: FPGA design plus HSS (6 MB)
make fetch-linux      # the Linux image for the card (186 MB)
make sd DEVICE=/dev/sdX CONFIRM=yes
make verify           # reads the board and compares it with the job; uses no programming cycle
make program CONFIRM=yes
make console
```

- `make fetch-job` and `make fetch-linux` download from Microchip's GitHub releases and check each
  file against a recorded checksum. Both come from the release tagged `v2025.03`, so they belong
  together (`LINUX=prebuilt`, the default). Git ignores `images/`.
- `make sd` refuses unless `DEVICE` is a whole, removable disk with nothing mounted, and unless you
  add `CONFIRM=yes`. It writes with `bmaptool`, which skips the image's empty blocks, so it is much
  faster than `dd`. Run `lsblk` before and after you insert the card to see its name. If your
  laptop's built-in card reader shows as non-removable, use a [USB](../Acronyms.md#usb) reader. `bmaptool` is not part of
  Ubuntu's default install: `sudo apt install bmap-tools`.
- `make program` is the guarded command from `../Libero/README.md`: it needs `CONFIRM=yes`, counts
  the cycle in this board's ledger, and warns as the count grows.
- Power the board from its USB-C port (J4) with the card inserted, and run `make console` in
  another terminal.

## Building the newest Linux

Microchip's prebuilt image is Linux 6.6 (March 2025), the last release of its Yocto project, which
is now archived. Microchip's current Linux is the `linux4microchip-2026.10` Buildroot release
(Linux 6.18). It has a configuration for this board, `mpfs_discovery_kit_defconfig`, and no
prebuilt image, so you build it. Add `LINUX=built` to select it.

### In a container (the default)

You need [Docker](../Acronyms.md#docker) and the build image: run `make image` once in [`../Docker`](../Docker/README.md). Then:

```
make build-linux LINUX=built         # 40 minutes to an hour, about 15 GB of disk
make sd DEVICE=/dev/sdX CONFIRM=yes LINUX=built
```

Buildroot runs in a container of the image, with the compiler that the image already holds, so it does not build a compiler first. The results land in
`images/built/` (`sdcard.img`, its `.bmap`, the kernel `Image`, the boot image `mpfs_discovery_kit.itb`, the HSS payload `payload.bin`, and Buildroot's
`buildroot.config`), and the downloaded sources land in `build/downloads` (Buildroot calls that folder `dl`). The build tree stays inside the container, so a
stopped or changed build continues when you run `make build-linux` again. When you have checked that the image boots, `make discard-linux-build` removes the
container and its 15 GB.

Besides Microchip's `mpfs_discovery_kit_defconfig`, the build applies three fragments from this folder:

- `external-toolchain.fragment` points Buildroot at the image's compiler.
- `kernel.fragment` turns off `CONFIG_STRICT_DEVMEM` and `CONFIG_IO_STRICT_DEVMEM`, so `/dev/mem` reaches the registers of the fabric blocks.
- `development.fragment` adds tools for working on the board (`gdbserver`, `lsof`, `htop`, `nano`, `rsync`, `memtool`, the `libgpiod` and `spi-tools` programs, `usbutils`,
  `dtc`, `ethtool`, `tcpdump` and `iperf3`), turns off `ccache`, makes the root file system image 512 MB, names `kernel.fragment`, and adds `rootfs-overlay/`. The overlay stops a failed
  check of the root file system from putting the board in Emergency Mode (see below), and sets `LLMNR=no` in `systemd-resolved` so that a name with no dot (`ping pf`) goes straight to DNS. `strace` is missing: the version in this Buildroot release does not
  compile against the kernel headers of Microchip's kernel.

On the board, `memtool md -l -s /dev/mem 0x60010000+0x10` reads the fabric DMA controller's version register (`00020064`). Make that your first check of a new card.

### On your computer (`BUILD_IN=host`)

`make build-linux BUILD_IN=host LINUX=built` runs Buildroot on your computer, builds its own compiler (about 25 minutes more), and leaves the results in
`build/buildroot/output/images/`. It needs these packages, and the board has booted its result:

```
sudo apt-get install subversion build-essential bison flex gettext libncurses5-dev texinfo \
    autoconf automake libtool mercurial git-core gperf gawk expat curl cvs libexpat-dev bzr unzip \
    bc python3-dev wget cpio rsync xxd bmap-tools libgnutls28-dev libgl1 \
    uuid-dev libssl-dev    # once, from Microchip's list, plus the two U-Boot also needs
make build-linux BUILD_IN=host       # about 1.5 hours the first time, about 20 GB; the image is build/buildroot/output/images/sdcard.img
```

Then write the card (see below), and build and program the design that goes with it. This is the route that a
board has run:

```
cd ../Board
make ref-build REF_DEMO= REF_HSS=yes REF_BUILD=build/ref-base     # the base design with the HSS (see ../Board/README.md)
make verify REF_BUILD=build/ref-base                              # compares the board with the job; no programming cycle
make program REF_BUILD=build/ref-base CONFIRM=yes                 # uses one programming cycle
cd ../Linux
make console                                                      # then power-cycle the board
```

`make fetch-job LINUX=built` downloads Microchip's v2026.10 job instead. Its fabric and [sNVM](../Acronyms.md#snvm) digests match the base
design you build, and its eNVM digest differs. It has not been programmed onto a board.

### Writing the card

On Linux, `make sd DEVICE=/dev/sdX CONFIRM=yes LINUX=built` writes the card. On a Mac, find the card's number
with `diskutil list`, check it with `diskutil info /dev/diskN` (it must say `Removable Media: Removable`), and run:

```
diskutil unmountDisk /dev/diskN
sudo dd if=images/built/sdcard.img of=/dev/rdiskN bs=4m      # a host build: build/buildroot/output/images/sdcard.img
diskutil eject /dev/diskN
```

`dd` overwrites whatever `N` names, so check it twice. An 8 GB card took about a minute for the 243 MB image. Some
built-in card readers do not work with Linux: the BCM57765 reader of a 2015 iMac timed out on every card, so use a USB reader
or another computer.

- `make build-linux` clones Microchip's external tree at `linux4microchip-2026.10` and Buildroot
  `2025.02.16` into `build/` (git ignores it), then configures and builds. Buildroot downloads the kernel
  and the packages, so it needs the network.
- Buildroot downloads with `wget -O`. A `~/.wgetrc` with `mirror` or `convert_links` makes that fail ("Cannot specify both -k ... and -O"),
  so `make build-linux` points `WGETRC` at an empty file in `build/` and leaves your file alone.
- The HSS in the job, the device tree and the kernel are built to go together, so use the job and the
  image from the same release. The job for `LINUX=built` is built for Libero 2026.1, and FlashPro
  Express 2025.2 might not read it. Use the one from the 2026.1 install if it fails.
- The card has three partitions: 8 MB, 64 MB (boot files) and the root file system, which fills the rest of the card.
  Log in as `root`: the console accepts an empty password, and SSH does not (see The network and SSH).

## The console

`make console` opens the Linux console (`/dev/serial/by-id/…-if02-port0`, the third channel of the board's FT4232 bridge,
[UART](../Acronyms.md#uart) C, wired to MSS MMUART4) at 115200 baud, and `make ports` lists the ports. Press Ctrl-] to leave. The
FlashPro5 appears as `/dev/ttyUSB0` and belongs to the group `dialout`, so add yourself with
`sudo usermod -aG dialout $USER` and log in again, or run `make console` with `PORT=` set to a
port you can open.

On a board running the Buildroot image (`LINUX=built`), this port shows the `buildroot login:` prompt at
115200 baud. Log in as `root`.

The bridge's other channels, found by sending on each board UART and listening on each channel (pyftdi, `ftdi://0x1514:0x2008/N`):

| FT4232 channel | Linux sees it as | Connected to |
|---|---|---|
| 2 (UART B) | not bound by `ftdi_sio`; reach it with libusb | MMUART1, `ttyS0` on the board: the HSS's own messages, and anything the board writes to it. Data that you send from the PC does not arrive (`../Board/Peripherals.md`) |
| 3 (UART C) | `/dev/ttyUSB0`, `-if02-port0` | MMUART4, `ttyS1`: the Linux console |
| 4 (UART D) | not bound; the AN5165 host tools use it | [HSIO](../Acronyms.md#hsio) bank 0 pins W21 and Y21: the base design connects them to MMUART0 through the fabric, and Linux's device tree has no node for it |

The fabric [CoreUART](../Acronyms.md#coreuart) of the base design (`ttyCOREUART5` on the board) goes to the mikroBUS pins E14 and E15, so it does not reach the bridge.

## The network and SSH

### The Buildroot image (`LINUX=built`), tested on a board

- The Ethernet interface is `end0`, not `eth0`. With a cable to the LAN it took an address by DHCP
  (`systemd-networkd`) in under a minute, and it answered ping.
- The host name is `buildroot`. The image has no `avahi-daemon`, so whether `buildroot.local` resolves depends
  on your computer and network. Use the address from `ip -br addr` on the console, or reserve an
  address for the board's [MAC](../Acronyms.md#mac) in your DHCP server.
- `sshd.service` runs and allows root logins, but not with an empty password: OpenSSH refuses it.
  On the console, add your public key (`mkdir -p /root/.ssh`, append the key to
  `/root/.ssh/authorized_keys`, and set that file's mode to 600), or set a password with `passwd`.
  Then `ssh root@<address>` works. A rewritten card has new host keys, so run `ssh-keygen -R <address>` first.
- Linux 6.18 sees 547 MB of the board's 1 GB of [RAM](../Acronyms.md#ram): the device tree reserves two non-cached [DMA](../Acronyms.md#dma) pools
  (64 MB and 256 MB) for the fabric. The root file system fills the card (5.3 GB free on an 8 GB card).

### The prebuilt Yocto image (the default)

I read these facts from the image's files and have not booted it:

- It runs `systemd-networkd`, with Microchip's `80-wired.network` file, which asks for DHCP on every
  Ethernet interface. The kernel has the Cadence [GEM](../Acronyms.md#gem) (`macb`) and Microchip [PHY](../Acronyms.md#phy) (`mscc`)
  drivers that the board's VSC8221 PHY needs.
- The host name is `mpfs-disco-kit`, and `avahi-daemon` runs, so a computer that does [mDNS](../Acronyms.md#mdns) can
  reach it as `mpfs-disco-kit.local`.
- OpenSSH's socket (`sshd.socket`) is enabled. `root` has an empty password and `sshd_config` allows
  empty-password logins, which is convenient for a bench board and unsafe on a shared network.
  Set a password with `passwd` or add your key, as above.

The PHY is managed over [MDIO](../Acronyms.md#mdio) through the fabric (see `../Board/README.md`), which the job's fabric
design provides. A different FPGA design needs that connection for Ethernet to work.

## When the board answers ping but SSH does not

On the Buildroot image, the symptoms are: the board answers `ping` and `buildroot.local`, port 22 is closed or resets, the console shows a
root shell and no login prompt, and `systemctl start` never returns. The board has booted into Emergency Mode, which starts a bare console shell and
a few units, and not `sshd`. Run these on the console:

```
systemctl --failed --no-pager
dmesg | grep -iE "ext4|mmcblk0|I/O error"
```

If `systemd-fsck-root.service` failed with "Resize inode not valid" or "UNEXPECTED INCONSISTENCY", the root file system needs a manual repair. Do not
run `systemctl start` here: it blocks. Repair the file system from the console, because `sshd` resets connections while the root is read-only:

```
journalctl --relinquish-var        # lets go of the journal file, so the root can become read-only
mount -o remount,ro /
e2fsck -fy /dev/mmcblk0p3
mount -o remount,rw /
sync
mount -o remount,ro /
reboot -f
```

**Read errors from the card.** If the console shows `I/O error, dev mmcblk0` during boot, followed by `EXT4-fs error` and `Remounting filesystem read-only`, `sshd` does not start and ssh
refuses connections although the board answers ping. This happened after programming a new job, and the board came up again after a power cycle. A file system that remounted
read-only may need the repair below. Run `dmesg | grep -c "I/O error"` after each boot: it should print 0.

**What causes the resize problem.** The image grows its root file system to fill the card on first boot (`x-systemd.growfs` in `/etc/fstab`). A card that fails a read
in the area it grows into aborts the resize, leaves the file system with an invalid resize inode, and the next boot's check refuses to repair it. Pulling power in the
middle of the first boot can do the same. Run `poweroff` and wait for the board to halt before you unplug it, and write the card from a good source.

**A card that keeps failing.** If the repair works and the next boot fails again, the card has a bad area. Use another card. To keep working with it, stop the resize and the
boot-time check (this changes only the card, not the image): on the console, with the root read-write,

```
ln -sf /dev/null /etc/systemd/system/systemd-growfs-root.service
cp /etc/fstab /etc/fstab.orig
sed -i 's|defaults,x-systemd.growfs\([ \t]*\)1\([ \t]*\)1|defaults\1 1\2 0|' /etc/fstab
sync
```

The file system then stays at its image size and its errors go unchecked at boot.

## Serial console details

When `make console` opens the port, you might see a couple of `␀` characters, and no prompt until you press Enter. The login prompt was printed at boot, before the terminal opened,
and `miniterm` does not replay old output. The `␀` characters are NUL bytes that arrive as the port opens. They are most likely a glitch on the line when the USB bridge
changes its modem lines. The console has a fixed 115200 baud rate and no auto-baud.

## References

- [Meta PolarFire SoC Yocto BSP releases](https://github.com/polarfire-soc/meta-polarfire-soc-yocto-bsp/releases):
  the Linux images.
- [Discovery Kit reference design releases](https://github.com/polarfire-soc/polarfire-soc-discovery-kit-reference-design/releases):
  the FPGA jobs, and the scripts that build them.
- [Linux boot flow](https://onlinedocs.microchip.com/oxy/GUID-6144D499-78AB-4E21-9291-C5654BEA413A-en-US-1/GUID-59609FA4-B8F9-46FE-B451-C536EB94CDAC.html):
  Microchip's description of the HSS boot.
