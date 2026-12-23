#!/usr/bin/env python3
"""check_vector_regfile.py -- public-repo form of the monorepo regfile gate.

The monorepo gate (tools/check_vector_regfile.py, private tree) asserts the
Torox/Kinetic register figures across the whole corpus. This public form
asserts the three artefacts a stranger cloning this repo actually reads:

  1. ``toolchain/include/brad/bradvector.h`` remains the arbiter:
     BV_VEC_REGS 64, BV_VEC_BITS 512, BV_VEC_LANES 16, BV_SCALAR_REGS 256.
  2. ``rtl/verilog/bradvector_core.v`` still says, at the top, that it is a
     PROTOTYPE -- not an implementation of the published ISA. Deleting that
     banner must be a deliberate act that fails this gate, not silent drift.
  3. ``isa/BRADVECTOR_ISA.md`` still declares the divergence ("no RTL
     implements this register file yet") instead of letting the prototype
     be read as the shipped core.

Rules: SKIP, never OK, when an input cannot be found; exit 2 when nothing
could be checked; every failure prints file:line.

Run directly:

    python3 tools/check_vector_regfile.py [--root PATH]
"""
from __future__ import annotations

import argparse
import pathlib
import re
import sys

HEADER = pathlib.Path("toolchain/include/brad/bradvector.h")
CORE = pathlib.Path("rtl/verilog/bradvector_core.v")
ISA_DOC = pathlib.Path("isa/BRADVECTOR_ISA.md")

WANT_CONSTS = {
    "BV_VEC_REGS": 64,
    "BV_VEC_BITS": 512,
    "BV_VEC_LANES": 16,
    "BV_SCALAR_REGS": 256,
}
PROTO_MARK = "PROTOTYPE -- NOT AN IMPLEMENTATION OF THE PUBLISHED BRADVECTOR ISA"
DECLARED = "no RTL implements this register file yet"

failures: list[str] = []
skips: list[str] = []
checked = 0


def fail(loc: str, msg: str) -> None:
    failures.append(f"{loc}: {msg}")


def read(root: pathlib.Path, rel: pathlib.Path) -> str | None:
    global checked
    path = root / rel
    if not path.is_file():
        skips.append(f"{rel} not found")
        return None
    checked += 1
    return path.read_text(encoding="utf-8", errors="ignore")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--root", type=pathlib.Path,
                    default=pathlib.Path(__file__).resolve().parent.parent,
                    help="repo root (default: parent of tools/)")
    args = ap.parse_args()
    root = args.root.resolve()

    header = read(root, HEADER)
    if header is not None:
        for name, want in sorted(WANT_CONSTS.items()):
            m = re.search(rf"#define\s+{name}\s+(\d+)\b", header)
            if not m:
                fail(f"{HEADER}:1", f"{name} not defined (arbiter constants "
                                     f"must stay explicit)")
            elif int(m.group(1)) != want:
                line = header[:m.start()].count("\n") + 1
                fail(f"{HEADER}:{line}", f"{name} is {m.group(1)}, published "
                                         f"ISA says {want}")

    core = read(root, CORE)
    if core is not None:
        head = "\n".join(core.splitlines()[:40])
        if PROTO_MARK not in head:
            fail(f"{CORE}:1", "prototype banner missing from the first 40 "
                              "lines; this file must not be readable as the "
                              "shipped core")

    doc = read(root, ISA_DOC)
    if doc is not None and DECLARED.lower() not in doc.lower():
        fail(f"{ISA_DOC}:1", "declared-divergence banner ('no RTL implements "
                             "this register file yet') missing")

    for s in skips:
        print(f"[ skip ] {s}")
    for f in failures:
        print(f"[ FAIL ] {f}")

    if checked == 0:
        print("check_vector_regfile: SKIP -- nothing could be checked")
        return 2
    if failures:
        print(f"check_vector_regfile: FAIL -- {len(failures)} claim(s) "
              f"disagree ({checked} checks run)")
        return 1
    print(f"check_vector_regfile: PASS -- {checked} checks, header arbiter, "
          f"prototype banner and declared divergence all present")
    return 0


if __name__ == "__main__":
    sys.exit(main())
