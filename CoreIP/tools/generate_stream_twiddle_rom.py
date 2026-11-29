#!/usr/bin/env python3
"""Write core_fft_stream_twiddle_rom.sv, the streaming FFT's twiddle tables.

Each entry of section s (0 to 2) is W = exp(-2 pi j k n / M) for the position of a result in its group of M samples (M = 256, 64 and 16), with k the index of the
result and n its place in its quarter of the group, as (round(cos * 131071), round(sin * 131071)). The last section multiplies by 1.0, which is 2**17.
The script takes the tables from CoreIP/model/corefft_stream.py, so the hardware and the Python model cannot drift apart.

    python CoreIP/tools/generate_stream_twiddle_rom.py          # rewrite the file
    python CoreIP/tools/generate_stream_twiddle_rom.py --check  # exit 1 if the file is out of date
"""

import argparse
import pathlib
import sys

CORE = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(CORE / "model"))

import corefft_stream  # noqa: E402

OUT = CORE / "core_fft_stream_twiddle_rom.sv"


def literal(v: int) -> str:
    return f"20'sd{v}" if v >= 0 else f"-20'sd{-v}"


def render() -> str:
    lines = [
        "// core_fft_stream_twiddle_rom.sv",
        "//",
        "// These are the twiddle tables of the streaming FFT (CoreIP/model/corefft_stream.py): for sections 0 to 2, the entry at a position inside a group of 256, 64 and 16",
        "// samples is W = exp(-2 pi j k n / M) as (round(131071 cos), round(131071 sin)), 18 bits; section 3 multiplies by 1.0 (2**17). CoreIP/tools/generate_stream_twiddle_rom.py",
        "// generates this file from the model, so do not edit it by hand.",
        "//",
        "// The read is combinational. The outputs are 20 bits wide so that 2**17 fits.",
        "",
        "module core_fft_stream_twiddle_rom (",
        "  input  logic        [1:0] section_i,",
        "  input  logic        [7:0] position_i,",
        "  output logic signed [19:0] real_o,",
        "  output logic signed [19:0] imaginary_o",
        ");",
        "",
        "  always_comb begin",
        "    real_o      = 20'sd131072;",
        "    imaginary_o = 20'sd0;",
        "    unique case (section_i)",
    ]
    for s in range(3):
        re, im = corefft_stream._TWIDDLES[s]
        lines.append(f"      2'd{s}: begin")
        lines.append("        unique case (position_i)")
        for p in range(len(re)):
            lines.append(f"          8'd{p}: begin real_o = {literal(int(re[p]))}; imaginary_o = {literal(int(im[p]))}; end")
        lines.append("          default: begin real_o = 20'sd0; imaginary_o = 20'sd0; end")
        lines.append("        endcase")
        lines.append("      end")
    lines += [
        "      default: begin real_o = 20'sd131072; imaginary_o = 20'sd0; end",
        "    endcase",
        "  end",
        "",
        "endmodule",
        "",
    ]
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    text = render()
    if args.check:
        if not OUT.exists() or OUT.read_text() != text:
            print(f"{OUT.name} is out of date: run python CoreIP/tools/generate_stream_twiddle_rom.py")
            return 1
        return 0
    OUT.write_text(text)
    print(f"wrote {OUT}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
