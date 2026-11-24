# Libero: install, licences, building and programming

This folder holds what every design in this repository shares when you
build it with Libero SoC on Linux, without the Libero GUI: the Make
rules (`libero.mk`), the 32-bit library that Libero's FFT generator
needs (`lib32/`), and this page. The page explains why each step exists,
so that you can tell what has gone wrong when one fails.

A directory that builds for the board includes `libero.mk`. Today that
is `../AN5165.hdl`, so run the `make` targets below there.

## Protect the Flash

The FPGA keeps its configuration in Flash that Microchip specifies for
only 1000 programming cycles. Building, simulating and verifying cost
nothing. Programming costs one cycle every time, whether or not
anything changed.

- `make verify` reads the Flash and compares it with the job. It does
  not program.
- `make program` refuses to run until you add `CONFIRM=yes`. It refuses
  a job whose checksum matches the last one you programmed (add
  `FORCE=yes` to override), and it warns once 500 cycles are recorded.
  For the directory's own build it first runs that directory's build
  check.
- Each successful `make program` adds a line to the board's own ledger,
  `~/.pf-discovery-programming-<serial>.log`, where `<serial>` is the USB serial number of
  the board's embedded programmer (`lsusb -v -d 1514:2008` shows it). `make program` needs
  exactly one board attached, so that it counts cycles against the board it programs.
  `make ledger` lists each board's ledger.

A ledger counts only what this machine's `make program` has done to that board. It
is a lower bound. Add a line to the file for cycles you used another way.

## Targets

| Target | What it does | Wears the board? |
|---|---|---|
| `make lib32` | Unpacks the 32-bit `libpng12` into `lib32/x` | no |
| `make libero-check` | Tests Libero, the IP vault, the licences and the display | no |
| `make license-start` | Starts the licence server if it is not running | no |
| `make ledger` | Shows the programming cycles recorded for each board | no |
| `make verify` | Compares the board's Flash with the job | no |
| `make program CONFIRM=yes` | Programs the job | **yes, one cycle** |

## Packages added to Ubuntu

These are the packages added to a stock Ubuntu 22.04 desktop on the
build machine, taken from its apt history. Everything else the Makefiles
use (`dpkg`, `sha256sum`, `seq`, `xset`, `grep`) comes with the desktop.
Python and Verilator are separate; the top-level `Makefile` has their
commands.

| Package | Why | Command |
|---|---|---|
| Microchip's 32-bit and X libraries (the list below) | Libero's tools and the 32-bit FFT core generator link against them | see below |
| `libxcb-cursor0` | Qt needs it for Libero's installer tool (`maintenancetool`) | `sudo apt install libxcb-cursor0` |
| `make` | Runs the Makefiles | `sudo apt install make` |
| `git`, `curl`, `unzip` | Clone the repository; fetch Microchip's files | `sudo apt install git curl unzip` |

Microchip ships its required-package list as
`/usr/local/microchip/Libero_SoC_2025.2/req_to_install.sh`; the install
log shows it run as one `apt install -y` line:

    sudo dpkg --add-architecture i386 && sudo apt update   # if apt cannot find :i386 packages
    sudo apt install -y libc6:i386 libdrm2:i386 libexpat1:i386 \
      libfontconfig1:i386 libfreetype6:i386 libglapi-mesa:i386 \
      libglib2.0-0:i386 libgl1:i386 libice6:i386 libsm6:i386 \
      libuuid1:i386 libx11-6:i386 libx11-xcb1:i386 libxau6:i386 \
      libxcb-dri2-0:i386 libxcb-glx0:i386 libxcb1:i386 \
      libxdamage1:i386 libxext6:i386 libxfixes3:i386 libxrender1:i386 \
      libxxf86vm1:i386 zlib1g:i386 libxcb-xinerama0 libxcb-xinput0 \
      xfonts-intl-asian xfonts-intl-chinese xfonts-intl-chinese-big \
      xfonts-intl-japanese xfonts-intl-japanese-big libxft2:i386 \
      libgtk2.0-0:i386 libcanberra-gtk-module:i386 libfreetype6-dev \
      libharfbuzz-dev gcc-multilib g++-multilib

`libgtk2.0-0:i386` is the one the FFT core's generator cannot start
without. `libpng12`, which that generator also wants, is not in Ubuntu
22.04; see "Display and 32-bit library". A machine with no desktop also
needs `x11-xserver-utils` (for `xset`) and a virtual display such as
`xvfb`; neither has been tried here.

## Install Libero

You install Libero yourself; this repository does not download it.

1. Download the Libero SoC 2025.2 Linux installer from Microchip's
   Libero page. The log of the working machine shows the offline
   installer, `Libero_SoC_2025.2_offline_lin.bin`.
2. Run it as root. It installs to `/usr/local/microchip/Libero_SoC_2025.2`
   and puts shared files in `/usr/local/microchip/common`. The result is
   about 40 GB with the IP cores.
3. Install the packages above first, so the tools can start.

The Makefiles assume that path. Set `LIBERO_HOME` if yours differs.

## Install the IP cores (MegaVault)

Libero ships without its IP cores: the FIR, FFT, UART, PLL and RAM blocks
that designs use. Scripts ask for exact core versions, and without the
cores every generation step fails with only "Generator ... failed". The
cores come as the MegaVault package:

    sudo /usr/local/microchip/Libero_SoC_2025.2/maintenancetool.sh \
        --accept-licenses --default-answer --confirm-command install MegaVault

This downloads about 3 GB and extracts 6 GB into
`Libero_SoC_2025.2/MegaVault/Libero_SoC_v2025.2_MegaVault/`. Libero
reads its vault from `/usr/local/microchip/common/vault` instead, and it
writes into the vault while it generates cores, so the vault must be a
real copy that you own. A symlink to the read-only install fails. Copy
it, keeping the executable bits (the core generators are inside it):

    sudo chown $USER /usr/local/microchip/common/vault
    cd /usr/local/microchip/common/vault
    rm -rf Data index.xml          # the empty ones Libero ships
    cp -r --no-preserve=ownership \
        /usr/local/microchip/Libero_SoC_2025.2/MegaVault/Libero_SoC_v2025.2_MegaVault/{index.xml,Data,Components} .
    chmod -R 755 Components Data

Do not use `--no-preserve=mode`: it strips the executable bits.
Libero can also set the vault location in its GUI (Project, then
Vault/Repositories settings) if you prefer to point it at the MegaVault.

## Licences

Libero, ModelSim and Synplify take licences from three vendor daemons,
so you run one licence server that serves all three.

### Get a licence file

Microchip offers free Silver and Evaluation licences (the working
machine's licence runs to March 2027). I have not checked which
licence types cover this design. Request one from
<https://www.microchipdirect.com/fpga-software-products/>
(Request Free License). You enter the MAC address of the machine that
will run the licence server, and the `License.dat` file arrives by
email. The licence is bound to that MAC address.

### Set up the server

Save the file as `/usr/local/microchip/flexlm/licenses.txt`. Edit only
the header lines. The server line takes the host name that clients will
use, then the MAC address and port 1702. Each daemon line takes the path
of that daemon, which Microchip supplies under
`/usr/local/microchip/Libero_SoC_2025.2/LicenseDaemons/` (copy
`actlmgrd`, `saltd`, `snpslmd` and `lmgrd` beside the licence file):

    SERVER pf 28F0763C6092 1702
    DAEMON actlmgrd /usr/local/microchip/flexlm/actlmgrd
    DAEMON saltd /usr/local/microchip/flexlm/saltd
    VENDOR snpslmd /usr/local/microchip/flexlm/snpslmd

Do not change anything below those lines. Releases from 2024.2 on use
`saltd` for ModelSim where older ones used `mgcld`.

Start the server with `make license-start`. It runs
`lmgrd -l /var/log/flexlm.log -c .../licenses.txt` as you, then waits for
`snpslmd` to come up. `make libero-check` shows whether the Libero,
Synplify and ModelSim features are all being served.

### Tell Libero where the server is

`Libero_SoC/Designer/bin/libero`, the launcher script, sets
`LM_LICENSE_FILE=1702@pf` itself, ignoring your environment. If your
server host is not named `pf`, edit that line (it is owned by root).

### Make the server start at boot (optional)

A systemd unit such as this one, in `/etc/systemd/system/flexlm.service`
(`sudo systemctl daemon-reload && sudo systemctl enable --now flexlm`),
runs it as your user:

    [Unit]
    Description=FlexLM License server
    After=network.target
    [Service]
    ExecStart=/usr/local/microchip/flexlm/lmgrd -l /var/log/flexlm.log -c /usr/local/microchip/flexlm/licenses.txt
    Restart=always
    User=youruser
    WorkingDirectory=/home/youruser
    [Install]
    WantedBy=multi-user.target

### Two traps

`snpslmd` takes lock files in `/var/tmp` (`lockACAD`, `lockadalmd`, and
dozens more). If `lmgrd` ever ran as root on this machine, root owns
them, `snpslmd` exits at start-up, and Synplify fails with "No such
feature exists" although the licence file lists it. Fix it once:

    sudo find /var/tmp -maxdepth 1 -name 'lock*' -user root \
        -exec chown "$USER": {} +

After you stop `lmgrd`, port 1702 stays busy for about 5 minutes, and
`lmgrd` retries until it frees. `make license-start` waits for it.

## Display and 32-bit library

The FFT core's generator, `CoreFFTGenerator.exe`, is a 32-bit GTK
program. It cannot start without an X display (`DISPLAY`), and it wants
`libpng12.so.0`, which Ubuntu 22.04 no longer packages. This folder
holds the Ubuntu 16.04 package for it, in `lib32/`, and:

    make lib32

unpacks it into `lib32/x` without installing anything. The builds put
that directory on `LD_LIBRARY_PATH` for you. The Makefile sets
`DISPLAY=:0` unless you have set it; on a machine with no desktop, start
a virtual display and set `DISPLAY` yourself before you build.

## Check, then build

    make libero-check

It tests each prerequisite above and says which section to revisit. It
takes seconds; a failed build costs about 12 minutes. The build targets
that use it are in the README of the directory that includes
`libero.mk`.

## Programming the board

    make verify         # reads the board; does not program
    make program CONFIRM=yes

Both use the directory's `JOB` (a Libero programming job). Add
`JOB=path/to/other.job` to program another one. Plug the board's USB
programmer port in first. `make verify` and `make program` run FlashPro
Express with a small Tcl script; they have not yet been run against a
board, so check their output the first time.

### USB access without `sudo`

FlashPro Express talks to the programmer through libusb, so you need
write access to its device node. Microchip's `fp6_env_install` script
(`Libero_SoC/Designer/bin/`, run once as root) writes
`/etc/udev/rules.d/88-cyusb.rules`:

    KERNEL=="*", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTR{idVendor}=="1514", MODE="666", TAG="cyusb_dev"

That works, but `MODE="666"` lets every user on the machine write to
any Microchip USB device. You can restrict it to a group instead. The
Discovery Kit's embedded FlashPro5 is vendor `1514`, product `2008`, and
the FlashPro6 is `1514:2009`. Put this in a rules file that sorts after
`88-cyusb.rules`, so it replaces the `666` mode (udev applies the last
assignment), for example `/etc/udev/rules.d/99-microchip-flashpro.rules`:

    SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTR{idVendor}=="1514", MODE="0660", GROUP="plugdev", TAG+="uaccess"

Then reload the rules, replug the board, and add yourself to the group
if you are not in it (log out and in again afterwards):

    sudo udevadm control --reload-rules && sudo udevadm trigger
    sudo usermod -aG plugdev $USER

`TAG+="uaccess"` also grants access to whoever is logged in at the
machine's console, whatever their groups. The `cyusb.conf` file that
the script writes to `/etc` is for a Cypress daemon and is not needed for
access.

The board's UART, which the Python host app uses, is a separate
interface. Opened through libusb (`ftdi://0x1514:0x2008/4`) it needs only
the rule above. Opened as a serial port it needs the `dialout` group
(`sudo usermod -aG dialout $USER`), and on a Linux machine with the
board attached the kernel's `ftdi_sio` driver claims interface 2 as
`/dev/ttyUSB0`, which is not the demo's UART.

## When it fails

| You see | The cause |
|---|---|
| `Generator '...' failed`, nothing else | The vault is empty, read-only, or has lost its executable bits; or there is no display. See "Install the IP cores" and "Display and 32-bit library". |
| `Cannot find Spirit core configuration file ... PFSOC_INIT_MONITOR 1.0.307` | Libero 2025.2 rejects that version; `../AN5165.hdl/Makefile` pins 1.0.309 in its build copy. |
| `Generator 'CoreFFT_GeneratorLinux' ... failed` | No display, or `libpng12.so.0` is missing. |
| `Synthesis failed`, `No such feature exists`, `synplifypro_actel` | `snpslmd` is not running. See "Two traps" under Licences. |
| `Unable to initialize gtk` | `DISPLAY` is not set. |

Warnings that are safe to ignore: "Bitstream not generated for eNVM"
(a job leaves the processor subsystem's boot Flash alone), "Back Level
protection is disabled", Gtk theme warnings, ModelSim's "Write and Read
from the same address" and Synplify's notes about pruned bits in the
FIR and FFT cores. The PLL's "Post-VCO" warning matters if you add
logic that crosses between the 50 MHz reference and the 200 MHz and
25 MHz outputs: that logic needs its own synchroniser.
