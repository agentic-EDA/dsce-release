"""Extract only successful RGB24 frame checks, omitting raw host and build logs."""
import argparse
import csv
from pathlib import Path
import re

result = re.compile(
    r"^RGB24 (\d+x\d+) simultaneous_reads_writes=(\d+)\n"
    r"PASS \1 samples=(\d+) bytes=(\d+) cycles=(\d+)$", re.M)
fields = "resolution samples bytes cycles overlap reference_stream".split()


def parse(path, order):
    rows = [(size, samples, length, cycles, overlap, "PASS")
            for size, overlap, samples, length, cycles in result.findall(path.read_text())]
    if [r[0] for r in rows] != order:
        raise ValueError(f"{path} must have PASS records for {order} in order")
    return rows


def save(path, first_column, rows):
    with path.open("w") as f:
        writer = csv.writer(f, lineterminator="\n")
        writer.writerow([first_column, *fields])
        writer.writerows(rows)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="directory with three runtime logs")
    root = parser.parse_args().directory
    frames = []
    for variant, sizes in [
        ("horizontal", ["640x480", "800x600", "1920x1080", "640x481"]),
        ("four_bands", ["1920x1080", "640x481"]),
    ]:
        rows = parse(root / (variant + ".log"), sizes)
        frames.extend((variant, *r) for r in rows)
    repeat = parse(root / "repeat.log", ["1920x1080"]*2)
    save(root / "parallel.csv", "variant", frames)
    save(root / "repeat.csv", "frame", [(i, *r) for i, r in enumerate(repeat, start=1)])
