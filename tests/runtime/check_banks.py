"""Audit RGB24 and reconstructed line banks in run.sh --memory RTLIL."""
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
            owner = "runtime" if module == "dsce_runtime" else module.split(".")[-1]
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

if __name__ == "__main__":
    actual = inspect(Path(sys.argv[1]))
    if actual != expected:
        raise ValueError(f"unexpected bank geometry or port count: {actual}")
    writer = csv.writer(sys.stdout, lineterminator="\n")
    writer.writerow(["owner", "bank", "depth", "width", "reads", "writes"])
    for key in sorted(actual):
        writer.writerow([*key, *actual[key]])
