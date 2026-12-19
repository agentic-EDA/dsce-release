#!/usr/bin/env python3
"""Compare unwaived Verilator diagnostics for two RTL trees on one package."""
import argparse
from collections import Counter
import csv
import os
from pathlib import Path
import re
import shutil
import subprocess
from tempfile import TemporaryDirectory

WARNING = re.compile(r"^%Warning-([A-Z0-9_]+): (.*?):(\d+):\d+: (.*)$")
INLINE = re.compile(r"/\*\s*verilator\s+lint_(?:on|off)\s+\w+\s*\*/")
LIMITS = {"WIDTH", "WIDTHTRUNC", "WIDTHEXPAND", "WIDTHCONCAT", "SELRANGE", "ASCRANGE",
          "LITENDIAN", "MULTIDRIVEN", "LATCH", "UNOPTFLAT", "UNSIGNED", "CMPCONST"}


def diagnostics(tree, package, compact):
    with TemporaryDirectory() as tmp:
        root = Path(tmp) / "rtl"
        shutil.copytree(tree, root)
        for file in root.rglob("*.sv*"):
            text = file.read_text()
            if "verilator lint_" in text:
                file.write_text(INLINE.sub("", text))
        a2c = root / "arch2code"
        interface = Path(os.environ.get("A2C_DIR", Path.home() / "devdisk/arch2code"))
        interface = interface / "interfaces/rdy_vld/rdy_vld_if.sv"
        if not interface.exists():
            interface = a2c / "interfaces/rdy_vld/rdy_vld_if.sv"
        design = a2c / "rtl/dsce_dsce_frame_package.sv"
        modules = sorted(set((a2c / "rtl").glob("dsce_*.sv")) - {design})
        flags = ["-DDSCE_COMPACT_PQR", "-DDSCE_COMPACT_LINE_STORE", "-DDSCE_FIXED_SSP"] if compact else []
        result = subprocess.run([os.environ.get("VERILATOR_BIN", "verilator"), "--lint-only",
            "--top-module", "dsce_frame_tb_wrapper", "-Wall", "-Wno-fatal", "-Irtl",
            *flags, interface, package.resolve(), design, *modules, root / "direct_leaves.sv",
            a2c / "user/dsce_frame_tb_wrapper.sv"], cwd=a2c, text=True,
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        if result.returncode:
            raise RuntimeError(result.stdout[-2000:])
        rows = Counter()
        for line in result.stdout.splitlines():
            match = WARNING.match(line)
            if match:
                rule, path, number, message = match.groups()
                file = (a2c / path).resolve()
                source = file.read_text().splitlines()[int(number)-1].strip()
                rows[rule, file.name, source, message] += 1
            elif line.startswith("%Warning"):
                raise ValueError(line)
        return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for field in ("before", "after", "package", "output"):
        parser.add_argument(field, type=Path)
    args = parser.parse_args()
    problems = []
    with args.output.open("w", newline="") as handle:
        writer = csv.writer(handle, lineterminator="\n")
        writer.writerow("compact rule file source message before after".split())
        for compact in (False, True):
            old, new = (diagnostics(tree, args.package, compact) for tree in (args.before, args.after))
            for key in sorted(old.keys() | new.keys()):
                writer.writerow([int(compact), *key, old[key], new[key]])
                if key[0] in LIMITS and new[key] > old[key]:
                    problems.append(key)
    if problems:
        raise SystemExit(f"New hardware diagnostics: {problems}")


if __name__ == "__main__":
    main()
