#!/usr/bin/env python3
"""Write the text of PDFs to text files, one "===== PAGE n of N =====" marker per page.

    .venv/bin/python Discovery/tools/extract_pdf_text.py OUT_DIR file.pdf [file.pdf ...]

Needs pypdf. Microchip's Discovery Kit user guide is AES-encrypted (it opens
without a password), so pypdf also needs the cryptography package. On an Intel
Mac, install a version that has a binary wheel:

    .venv/bin/python -m pip install pypdf
    .venv/bin/python -m pip install --only-binary=:all: "cryptography<=48.0.1"

The text order is the order the PDF draws it in, so for a schematic a ball
number and its net name may be far apart. Tables in a user guide usually keep
their rows together.
"""

import pathlib
import sys

from pypdf import PdfReader


def main() -> int:
    out = pathlib.Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    status = 0
    for name in sys.argv[2:]:
        path = pathlib.Path(name)
        try:
            reader = PdfReader(path)
            count = len(reader.pages)
        except Exception as exc:                       # an unreadable file must not hide the others
            print(f"{path.name}: cannot open: {type(exc).__name__}: {str(exc)[:100]}",
                  file=sys.stderr)
            status = 1
            continue
        with open(out / f"{path.stem}.txt", "w") as f:
            for number, page in enumerate(reader.pages, 1):
                try:
                    text = page.extract_text()
                except Exception as exc:
                    text = f"[extraction failed: {exc}]"
                    status = 1
                f.write(f"\n===== PAGE {number} of {count} =====\n{text}\n")
        print(f"{path.name}: {count} pages")
    return status


if __name__ == "__main__":
    raise SystemExit(main())
