# Linux on the Discovery Kit

This folder fetches Microchip's prebuilt Linux image and FPGA job for the PolarFire SoC Discovery
Kit, writes the image to a microSD card, and opens the serial console. Run `make` here to list the
targets, and set up Libero and the programmer first (see [`../Libero/README.md`](../Libero/README.md)).

## How the board boots Linux

1. The FPGA job holds the fabric design and the HSS (Hart Software Services), the boot loader that
   runs on the chip's first core. `make program` writes it to the chip's Flash.
2. At power-up the HSS looks for a Linux payload on the microSD card (J17) and starts it.
3. Linux brings up the MSS peripherals (serial port, Ethernet and so on) through the device tree
   that comes with the image.

The AN5165 design in `AN5165.hdl/` has no HSS and no MSS set-up, so the board does not boot Linux
while it holds that design. Program the job from this folder to run Linux, and program the AN5165
design again to go back to the demo. Each change uses one of the Flash's 1000 programming cycles
(see `../Libero/README.md`, Protect the Flash).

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
  laptop's built-in card reader shows as non-removable, use a USB reader. `bmaptool` is not part of
  Ubuntu's default install: `sudo apt install bmap-tools`.
- `make program` is the guarded command from `../Libero/README.md`: it needs `CONFIRM=yes`, counts
  the cycle in this board's ledger, and warns as the count grows.
- Power the board from its USB-C port (J4) with the card inserted, and run `make console` in
  another terminal.

## Building the newest Linux

Microchip's prebuilt image is Linux 6.6 (March 2025), the last release of its Yocto project, which
is now archived. Microchip's current Linux is the `linux4microchip-2026.10` Buildroot release
(Linux 6.18). It has a configuration for this board, `mpfs_discovery_kit_defconfig`, and no
prebuilt image, so you build it. Add `LINUX=built` to select it:

```
sudo apt-get install subversion build-essential bison flex gettext libncurses5-dev texinfo \
    autoconf automake libtool mercurial git-core gperf gawk expat curl cvs libexpat-dev bzr unzip \
    bc python3-dev wget cpio rsync xxd bmap-tools libgnutls28-dev libgl1    # once, from Microchip's list
make build-linux                     # an hour or more, about 20 GB; the image is build/buildroot/output/images/sdcard.img
make fetch-job LINUX=built           # reference design v2026.10: fabric design plus HSS 2026.10
make sd DEVICE=/dev/sdX CONFIRM=yes LINUX=built
make verify LINUX=built
make program CONFIRM=yes LINUX=built
```

- `make build-linux` clones Microchip's external tree at `linux4microchip-2026.10` and Buildroot
  `2025.02.16` into `build/` (git ignores it), then configures and builds. Buildroot downloads the kernel
  and the packages, so it needs the network.
- The HSS in the job, the device tree and the kernel are built to go together, so use the job and the
  image from the same release. The job for `LINUX=built` is built for Libero 2026.1, and FlashPro
  Express 2025.2 might not read it. Use the one from the 2026.1 install if it fails.
- The image's first partition holds U-Boot inside an HSS payload, and its login is whatever
  Microchip's `mpfs_discovery_kit` overlay sets: read the console banner before assuming a login.

## The console

`make console` opens the board's second serial port (`/dev/serial/by-id/…-if02-port0`, the
FlashPro5's UART B) at 115200 baud, and `make ports` lists the ports. Press Ctrl-] to leave. The
FlashPro5 appears as `/dev/ttyUSB0` and belongs to the group `dialout`, so add yourself with
`sudo usermod -aG dialout $USER` and log in again, or run `make console` with `PORT=` set to a
port you can open.

I have not yet confirmed that this port carries the HSS and Linux console on a real board, nor the
baud rate. If `make console` is silent, try the third port (`-if03-port0`) with `PORT=`.

## The network and SSH

The image's own files show how it is set up:

- It runs `systemd-networkd`, with Microchip's `80-wired.network` file. That file asks for DHCP on every
  Ethernet interface, so a board that has a cable to your LAN joins it and takes an address
  from your DHCP server. The kernel has the Cadence GEM (`macb`) and Microchip PHY (`mscc`)
  drivers that the board's VSC8221 PHY needs.
- The host name is `mpfs-disco-kit`, and `avahi-daemon` runs, so a computer that does mDNS can
  reach it as `mpfs-disco-kit.local`. Otherwise read the address from your router, or from the
  console with `ip addr`.
- OpenSSH is installed and its socket (`sshd.socket`) is enabled, so SSH answers when the network is up.
  `root` has an empty password and `sshd_config` allows root logins with an empty password. That is
  convenient for a bench board, and unsafe on a network you share. Set a root password
  with `passwd` on the console, and add your public key to `/root/.ssh/authorized_keys`.

The PHY is managed over MDIO through the fabric (see `../Board/README.md`), which the job's fabric
design provides. A different FPGA design needs that connection for Ethernet to work.

## References

- [Meta PolarFire SoC Yocto BSP releases](https://github.com/polarfire-soc/meta-polarfire-soc-yocto-bsp/releases):
  the Linux images.
- [Discovery Kit reference design releases](https://github.com/polarfire-soc/polarfire-soc-discovery-kit-reference-design/releases):
  the FPGA jobs, and the scripts that build them.
- [Linux boot flow](https://onlinedocs.microchip.com/oxy/GUID-6144D499-78AB-4E21-9291-C5654BEA413A-en-US-1/GUID-59609FA4-B8F9-46FE-B451-C536EB94CDAC.html):
  Microchip's description of the HSS boot.
