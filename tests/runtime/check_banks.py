"""Audit RGB24 and reconstructed line banks in run.sh --memory RTLIL."""
import argparse
import csv
from pathlib import Path
import re
import sys


def inspect(path):
    records = {}
    memory = False
    for line in path.read_text().splitlines():
        if line.startswith("module "):
            module = line.split()[1].lstrip("\\")
            if module == "dsce_runtime":
                owner = "runtime"
            elif ".stripes[" in module:
                owner = module.split("$dsce_runtime.")[-1].replace(".engine.dut.", ".")
            else:
                owner = module.split(".")[-1]
        elif line.startswith("  cell "):
            fields = line.split()
            memory = fields[1] == "$mem_v2"
            if memory:
                key = owner, fields[2].lstrip("\\")
                assert key not in records
                params = records[key] = {}
        elif line.startswith("    parameter ") and memory:
            match = re.fullmatch(r"    parameter \\(WIDTH|SIZE|RD_PORTS|WR_PORTS) (\d+)", line)
            if match:
                params[match[1]] = int(match[2])
    return {k: tuple(v[name] for name in ("SIZE", "WIDTH", "RD_PORTS", "WR_PORTS"))
            for k, v in records.items()}


expected = {("runtime", "payload"): (1920, 64, 1, 1)}
for i in range(2):
    expected["runtime", f"bands[{i}].source"] = (15360, 24, 1, 1)
    for plane in ("y", "co", "cg"):
        expected[f"line_store_c{i}_i0", "ls_" + plane] = (670, 9, 2, 1)

def striped_banks(workers):
    if workers == 0:
        return expected
    result = {}
    for s in range(workers):
        result["runtime", f"workers[{s}].last"] = (2, 3, 1, 1)
        for p in range(3):
            group = f"workers[{s}].stripes[{p}]"
            result["runtime", group + ".payload"] = (640, 64, 1, 1)
            for i in range(2):
                result["runtime", f"{group}.banks[{i}].source"] = (5120, 24, 1, 1)
                for plane in ("y", "co", "cg"):
                    result[f"{group}.line_store_c{i}_i0", "ls_" + plane] = (670, 9, 2, 1)
    return result



def row_banks(workers, slots=5):
    if workers not in range(1, 5):
        raise ValueError("row streaming requires 1 to 4 workers")
    banks = {}
    for s in range(workers):
        for p in range(3):
            group = f"workers[{s}].stripes[{p}]"
            for b in range(1 if workers == 1 else slots):
                banks["runtime", group + f".banks[{b}].source"] = (640, 24, 1, 1)
            for i in range(2):
                for b in range(2):
                    banks[f"{group}.pixel_frontend_c{i}_i0", f"row_bank[{b}].pixels"] = (320, 24, 1, 1)
                for plane, bits in enumerate((8, 9, 9)):
                    banks[f"{group}.line_store_c{i}_i0", f"plane[{plane}].samples"] = (640, bits, 1, 1)
    return banks


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("rtlil", type=Path)
    parser.add_argument("--workers", type=int, choices=range(5), default=1)
    parser.add_argument("--rows", action="store_true")
    parser.add_argument("--slots", type=int, choices=[4, 5], default=5)
    args = parser.parse_args()
    actual = inspect(args.rtlil)
    target = row_banks(args.workers, args.slots) if args.rows else striped_banks(args.workers)
    if actual != target:
        raise ValueError(f"unexpected bank geometry or port count: {actual}")
    writer = csv.writer(sys.stdout, lineterminator="\n")
    writer.writerow(["owner", "bank", "depth", "width", "reads", "writes"])
    for key in sorted(actual):
        writer.writerow([*key, *actual[key]])
