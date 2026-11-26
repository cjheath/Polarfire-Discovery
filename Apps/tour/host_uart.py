"""host_uart.py sends data both ways between the host and two UARTs of the Discovery Kit through the board's USB cable.

    python3 host_uart.py root@10.10.3.223          # run it on the computer that the board's USB cable plugs into

The host reaches the board with ssh (the key must work without a password). The two UARTs:

    MMUART1, /dev/ttyS0 on the board, FTDI channel B: the host reaches it through pyftdi as ftdi://0x1514:0x2008/2.
    MMUART4, /dev/ttyS1 on the board, FTDI channel C: the host sees it as the ttyUSB device with "if02" in its /dev/serial/by-id name.

The fabric CoreUART (/dev/ttyCOREUART5) is on the mikroBUS pins, not on the USB cable, and FTDI channel D (pins W21 and Y21) belongs to
MSS MMUART_0 in the base design, so neither is tested here.

The Linux login prompt runs on MMUART4. The test stops that service while it runs and starts it again at the end.
It needs pyserial and pyftdi (the repository's Python environment has both).
"""
import glob
import hashlib
import random
import subprocess
import sys
import threading
import time

import serial

BOARD = sys.argv[1] if len(sys.argv) > 1 else "root@buildroot.local"
FTDI_URL = "ftdi://0x1514:0x2008/%d"
failures = 0


def report(ok, what):
    global failures
    failures += 0 if ok else 1
    print(("ok    " if ok else "FAIL  ") + what, flush=True)


def ssh(command, **kwargs):
    return subprocess.run(["ssh", "-o", "BatchMode=yes", BOARD, command], capture_output=True, text=True, timeout=60, **kwargs)


class Reader(threading.Thread):
    """Reads a port in the background, so that no byte waits in the host's small receive buffer (about 4 KB) while a command runs."""

    def __init__(self, port):
        super().__init__(daemon=True)
        self.port = port
        self.data = bytearray()
        self.stop = False

    def run(self):
        while not self.stop:
            self.data += self.port.read(4096)

    def finish(self, quiet):
        """Waits until nothing has arrived for `quiet` seconds, stops, and returns the bytes."""
        last, size = time.time(), len(self.data)
        while time.time() - last < quiet:
            time.sleep(0.05)
            if len(self.data) != size:
                last, size = time.time(), len(self.data)
        self.stop = True
        self.join()
        return bytes(self.data)


def board_to_host(port, device, baud, label):
    text = "".join("LINE %04d 0123456789abcdefghijklmnopqrstuvwxyz\n" % i for i in range(200)).encode()
    port.reset_input_buffer()
    reader = Reader(port)
    reader.start()
    command = (f"stty -F {device} {baud} raw -echo -crtscts && "
               f"awk 'BEGIN {{ for (i = 0; i < 200; i++) printf \"LINE %04d 0123456789abcdefghijklmnopqrstuvwxyz\\n\", i }}' >{device}")
    done = ssh(command)
    got = reader.finish(1.5)
    if done.returncode != 0:
        report(False, f"{label} {baud} baud, board to host: the board command failed: {done.stderr.strip()}")
        return
    detail = ""
    if got != text:
        n = next((i for i in range(min(len(got), len(text))) if got[i] != text[i]), min(len(got), len(text)))
        detail = f", and the first difference is at byte {n}"
    report(got == text, f"{label} {baud} baud, board to host: {len(got)} of {len(text)} bytes arrived{detail}")


def host_to_board(port, device, baud, label):
    random.seed(baud)
    data = bytes(random.randrange(256) for _ in range(4096))
    command = f"stty -F {device} {baud} raw -echo -crtscts && timeout 12 head -c {len(data)} {device} | sha256sum"
    proc = subprocess.Popen(["ssh", "-o", "BatchMode=yes", BOARD, command], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    time.sleep(3.0)
    port.write(data)
    port.flush()
    try:
        out, err = proc.communicate(timeout=30)
    except subprocess.TimeoutExpired:
        proc.kill()
        report(False, f"{label} {baud} baud, host to board: the board did not finish")
        return
    want = hashlib.sha256(data).hexdigest()
    got = out.split()[0] if out.split() else ""
    report(got == want, f"{label} {baud} baud, host to board: 4096 random bytes" + ("" if got == want else f", checksum {got[:12] or 'none'} not {want[:12]}"))


def through_pyftdi(channel, device, label, bauds):
    from pyftdi.serialext import serial_for_url
    for baud in bauds:
        port = serial_for_url(FTDI_URL % channel, baudrate=baud, timeout=0.2)
        try:
            board_to_host(port, device, baud, label)
            host_to_board(port, device, baud, label)
        finally:
            port.close()


def main():
    from pyftdi.ftdi import Ftdi
    for register in (lambda: Ftdi.add_custom_vendor(0x1514, "Microsemi"), lambda: Ftdi.add_custom_product(0x1514, 0x2008, "Embedded FlashPro5")):
        try:
            register()
        except ValueError:
            pass   # already registered

    through_pyftdi(2, "/dev/ttyS0", "MMUART1", (115200, 921600))

    names = glob.glob("/dev/serial/by-id/*FlashPro5*if02*")
    if not names:
        report(False, "no /dev/serial/by-id/*FlashPro5*if02* (is the board's USB cable plugged into this computer?)")
    else:
        ssh("systemctl stop serial-getty@ttyS1.service")
        try:
            for baud in (115200, 921600):
                with serial.Serial(names[0], baud, timeout=0.2, rtscts=False) as port:
                    board_to_host(port, "/dev/ttyS1", baud, "MMUART4")
                    host_to_board(port, "/dev/ttyS1", baud, "MMUART4")
        finally:
            ssh("systemctl start serial-getty@ttyS1.service")
    print(f"{failures} failed")
    sys.exit(1 if failures else 0)


main()
