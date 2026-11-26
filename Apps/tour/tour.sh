#!/bin/sh
# tour.sh checks the devices of the Discovery Kit from Linux, one section at a time, and prints ok, FAIL or skip for each check.
#
#   sh tour.sh                run every section
#   sh tour.sh net sd         run only those sections
#   HOST=10.10.1.13 sh tour.sh net     name a computer to ping and to measure throughput against
#
# Sections: system leds gpio pwm i2c net sd rtc rng dma uart. The checks write nothing to the SD card or the flash.

passed=0
failed=0
skipped=0

ok()   { echo "ok    $*"; passed=$((passed + 1)); }
bad()  { echo "FAIL  $*"; failed=$((failed + 1)); }
skip() { echo "skip  $*"; skipped=$((skipped + 1)); }
info() { echo "      $*"; }
check() { what=$1; shift; if "$@" >/dev/null 2>&1; then ok "$what"; else bad "$what"; fi; }
heading() { echo; echo "== $*"; }

# rail NAME LABEL NOMINAL_MV: checks that a rail that the system controller measures is within 10% of its nominal voltage.
rail() {
    for f in /sys/class/hwmon/hwmon*/in*_label; do
        [ "$(cat "$f")" = "$1" ] || continue
        mv=$(cat "${f%_label}_input")
        pct=$((mv * 100 / $2))
        if [ "$pct" -ge 90 ] && [ "$pct" -le 110 ]; then ok "$1 reads $mv mV ($pct% of $2 mV)"; else bad "$1 reads $mv mV ($pct% of $2 mV)"; fi
        return
    done
    skip "no reading for $1"
}

s_system() {
    heading "system"
    info "$(uname -srm)"
    cores=$(grep -c '^processor' /proc/cpuinfo)
    [ "$cores" -eq 4 ] && ok "four application cores online" || bad "$cores cores online, expected 4"
    kb=$(awk '/MemTotal/ {print $2}' /proc/meminfo)
    [ "$kb" -gt 400000 ] && ok "memory: $((kb / 1024)) MB visible" || bad "memory: only $((kb / 1024)) MB visible"
    if command -v systemctl >/dev/null; then
        n=$(systemctl --failed --no-legend 2>/dev/null | wc -l)
        [ "$n" -eq 0 ] && ok "no failed systemd units" || bad "$n failed systemd units"
    fi
    # The junction limit of the MPFS095T is 100 C (extended commercial and industrial grades). temp1_max is the highest value that the
    # driver has sampled since it loaded, not a limit.
    for h in /sys/class/hwmon/hwmon*; do
        [ -e "$h/temp1_input" ] || continue
        t=$(cat "$h/temp1_input")
        if [ "$t" -lt 100000 ]; then ok "temperature $((t / 1000)) C (junction limit 100 C)"; else bad "temperature $((t / 1000)) C reaches the junction limit of 100 C"; fi
        [ -e "$h/temp1_max" ] && info "the highest temperature seen since the driver loaded: $(($(cat "$h/temp1_max") / 1000)) C"
    done
    rail U1P05 1050
    rail U1P8 1800
    rail U2P5 2500
}

s_leds() {
    heading "leds (LED1 to LED8: the readback is checked; look at the board to see them light in turn)"
    for n in 1 2 3 4 5 6 7 8; do
        d=/sys/class/leds/led$n
        [ -d "$d" ] || { bad "led$n is missing"; continue; }
        old=$(cat $d/brightness)
        echo 1 >$d/brightness; on=$(cat $d/brightness)
        sleep 0.15
        echo 0 >$d/brightness; off=$(cat $d/brightness)
        echo "$old" >$d/brightness
        [ "$on" -gt 0 ] && [ "$off" -eq 0 ] && ok "led$n switches on and off" || bad "led$n: read $on when on and $off when off"
    done
}

s_gpio() {
    heading "gpio"
    chips=$(ls /dev/gpiochip* 2>/dev/null | wc -l)
    [ "$chips" -ge 2 ] && ok "$chips gpio chips" || bad "$chips gpio chips, expected 2"
    named=$(gpioinfo 2>/dev/null | grep -c '"led[1-8]"')
    [ "$named" -eq 8 ] && ok "the eight LED lines are claimed by the leds driver" || bad "$named LED lines claimed, expected 8"
    # DIP5 to DIP8 reach MSS GPIO2, lines 25 to 28 (the second chip). The libgpiod 2 syntax has -c; version 1 has none.
    v=$(gpioget -c gpiochip1 25 26 27 28 2>/dev/null || gpioget gpiochip1 25 26 27 28 2>/dev/null)
    if [ -n "$v" ]; then ok "DIP5 to DIP8 read as: $(echo $v | tr '\n' ' ')"; else bad "cannot read gpiochip1 lines 25 to 28"; fi
}

s_pwm() {
    heading "pwm (CorePWM)"
    d=/sys/class/pwm/pwmchip0
    [ -d $d ] || { bad "no pwmchip0"; return; }
    info "$(cat $d/npwm) channels"
    echo 0 >$d/export 2>/dev/null
    if [ -d $d/pwm0 ]; then
        echo 1000000 >$d/pwm0/period; echo 250000 >$d/pwm0/duty_cycle; echo 1 >$d/pwm0/enable
        [ "$(cat $d/pwm0/period)" = 1000000 ] && [ "$(cat $d/pwm0/duty_cycle)" = 250000 ] && [ "$(cat $d/pwm0/enable)" = 1 ] \
            && ok "channel 0 holds period 1 ms, duty 25% and is enabled" || bad "channel 0 did not keep its settings"
        echo 0 >$d/pwm0/enable
        echo 0 >$d/unexport
    else
        bad "cannot export pwm channel 0"
    fi
}

s_i2c() {
    heading "i2c (nothing is attached to the Discovery Kit's buses unless you add it)"
    i2cdetect -l | while read -r line; do info "$line"; done
    for b in $(i2cdetect -l | awk '{sub("i2c-", "", $1); print $1}'); do
        if out=$(timeout 30 i2cdetect -y -r "$b" 2>&1); then
            found=$(echo "$out" | sed 1d | cut -d: -f2 | tr -s ' ' '\n' | grep -c '^[0-9a-f][0-9a-f]$')
            ok "bus $b scans; $found devices answer"
        else
            bad "bus $b: the scan failed or timed out"
        fi
    done
}

s_net() {
    heading "net (Ethernet: VSC8221 PHY through the MSS GEM)"
    e=end0
    [ "$(cat /sys/class/net/$e/carrier 2>/dev/null)" = 1 ] && ok "$e has a link" || { bad "$e has no link"; return; }
    info "$(ethtool $e | awk '/Speed|Duplex|PHYAD/ {printf "%s %s  ", $1, $2}')"
    [ "$(cat /sys/class/net/$e/speed)" = 1000 ] && ok "link speed is 1000 Mb/s" || bad "link speed is $(cat /sys/class/net/$e/speed) Mb/s"
    gw=$(ip route | awk '/default/ {print $3; exit}')
    host=${HOST:-$gw}
    if [ -n "$host" ] && ping -c 3 -W 2 "$host" >/dev/null 2>&1; then ok "ping $host"; else bad "ping ${host:-(no gateway)}"; fi
    if [ -n "$HOST" ] && command -v iperf3 >/dev/null; then
        if out=$(iperf3 -c "$HOST" -t 4 2>&1); then
            ok "iperf3 to $HOST: $(echo "$out" | awk '/receiver/ {print $7, $8}')"
        else
            skip "iperf3 to $HOST: run iperf3 -s there first"
        fi
    else
        skip "no throughput check: set HOST to a computer that runs iperf3 -s"
    fi
}

s_sd() {
    heading "sd (read only)"
    dev=/dev/mmcblk0
    [ -b $dev ] || { bad "no $dev"; return; }
    info "$(($(cat /sys/block/mmcblk0/size) / 2048)) MB, name $(cat /sys/block/mmcblk0/device/name 2>/dev/null)"
    a=$(dd if=$dev bs=1M count=16 2>/dev/null | sha256sum)
    b=$(dd if=$dev bs=1M count=16 2>/dev/null | sha256sum)
    [ "$a" = "$b" ] && ok "two reads of the first 16 MB match" || bad "two reads of the first 16 MB differ"
    r=$(dd if=$dev of=/dev/null bs=1M count=64 skip=16 2>&1 | tail -1)
    ok "read 64 MB: $r"
}

s_rtc() {
    heading "rtc"
    if out=$(hwclock -r 2>&1); then ok "the RTC reads: $out"; else bad "hwclock -r: $out"; fi
}

s_rng() {
    heading "rng"
    [ -c /dev/hwrng ] || { bad "no /dev/hwrng"; return; }
    n=$(od -An -v -tu1 -N 65536 /dev/hwrng | tr -s ' ' '\n' | grep -v '^$' | sort -un | wc -l)
    [ "$n" -ge 250 ] && ok "64 KB from the hardware generator hold $n of the 256 byte values" || bad "64 KB hold only $n distinct byte values"
    a=$(dd if=/dev/hwrng bs=64 count=1 2>/dev/null | sha256sum); b=$(dd if=/dev/hwrng bs=64 count=1 2>/dev/null | sha256sum)
    [ "$a" != "$b" ] && ok "two reads differ" || bad "two reads were identical"
}

s_dma() {
    heading "dma (the udmabuf regions in DDR; the DMA controller itself is not exercised)"
    for dev in /dev/udmabuf-*; do
        [ -c "$dev" ] || continue
        name=${dev#/dev/}
        size=$(cat /sys/class/u-dma-buf/$name/size 2>/dev/null)
        dd if=/dev/urandom of=/tmp/tour_src bs=1M count=1 2>/dev/null
        if dd if=/tmp/tour_src of="$dev" bs=1M count=1 2>/dev/null && dd if="$dev" of=/tmp/tour_back bs=1M count=1 2>/dev/null && cmp -s /tmp/tour_src /tmp/tour_back; then
            ok "$name ($((size / 1048576)) MB): 1 MB written and read back"
        else
            bad "$name: the read back differs or the write failed"
        fi
    done
    rm -f /tmp/tour_src /tmp/tour_back
}

s_uart() {
    heading "uart (the ports only; host_uart.py sends data through the USB cable)"
    for dev in /dev/ttyS0 /dev/ttyS1 /dev/ttyCOREUART5; do
        [ -c $dev ] || { bad "no $dev"; continue; }
        case $dev in
        /dev/ttyS0) check "$dev (MMUART1, FTDI channel B) answers stty" stty -F $dev;;
        /dev/ttyS1) skip "$dev is the Linux console (MMUART4, FTDI channel C), with a login on it";;
        *) check "$dev (the fabric CoreUART, mikroBUS pins E14 and E15) answers stty" stty -F $dev;;
        esac
    done
}

all="system leds gpio pwm i2c net sd rtc rng dma uart"
for s in ${*:-$all}; do
    if command -v s_$s >/dev/null 2>&1 || type s_$s >/dev/null 2>&1; then s_$s; else echo "no section $s (sections: $all)"; failed=$((failed + 1)); fi
done
echo
echo "$passed ok, $failed failed, $skipped skipped"
[ "$failed" -eq 0 ]
