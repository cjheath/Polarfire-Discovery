#!/usr/bin/env python3
"""Write core_fft_twiddle_rom.sv, the FFT's 128-entry twiddle table.

Each entry is W[k] = (round(32767 cos(2 pi k / 256)), round(-32767 sin(2 pi
k / 256))) for k = 0 to 127, the values of AN5165.hdl/DemoHardware.md section 7.2.
The script takes them from CoreIP/model/corefft.py, so the hardware and the
Python model cannot drift apart.

    python CoreIP/tools/generate_twiddle_rom.py          # rewrite the file
    python CoreIP/tools/generate_twiddle_rom.py --check  # exit 1 if the file is out of date
"""

import argparse
import pathlib
import sys

CORE = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(CORE / "model"))

import corefft  # noqa: E402

OUT = CORE / "core_fft_twiddle_rom.sv"


def render() -> str:
    lines = [
        "// core_fft_twiddle_rom.sv",
        "//",
        "// This is the FFT twiddle table of AN5165.hdl/DemoHardware.md section 7.2:",
        "//   W[k] = (round(32767 cos(2 pi k / 256)), round(-32767 sin(2 pi k / 256))),",
        "// for k = 0 to 127. CoreIP/tools/generate_twiddle_rom.py generates it from",
        "// CoreIP/model/corefft.py, so do not edit it by hand.",
        "//",
        "// The read is synchronous: the entry for address_i appears after the clock edge.",
        "",
        "module core_fft_twiddle_rom (",
        "  input  logic               clk_i,",
        "  input  logic        [6:0]  address_i,",
        "  output logic signed [15:0] real_o,",
        "  output logic signed [15:0] imaginary_o",
        ");",
        "",
        "  always_ff @(posedge clk_i) begin",
        "    unique case (address_i)",
    ]
    for k in range(128):
        re, im = int(corefft._TWIDDLE_RE[k]), int(corefft._TWIDDLE_IM[k])
        lines.append(f"      7'd{k}: begin real_o <= 16'sd{re}; imaginary_o <= {'-' if im < 0 else ''}16'sd{abs(im)}; end"
                     if re >= 0 else
                     f"      7'd{k}: begin real_o <= -16'sd{abs(re)}; imaginary_o <= {'-' if im < 0 else ''}16'sd{abs(im)}; end")
    lines += [
        "      default: begin real_o <= 16'sd0; imaginary_o <= 16'sd0; end",
        "    endcase",
        "  end",
        "",
        "endmodule",
        "",
    ]
    return "\n".join(lines)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--check", action="store_true", help="do not write; fail if the file differs")
    args = ap.parse_args()
    text = render()
    if args.check:
        if not OUT.exists() or OUT.read_text() != text:
            print(f"{OUT} is out of date; run this script without --check", file=sys.stderr)
            return 1
        print(f"{OUT} is up to date")
        return 0
    OUT.write_text(text)
    print(f"wrote {OUT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
