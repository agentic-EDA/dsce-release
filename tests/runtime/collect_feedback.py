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
    parser.add_argument("directory", type=Path, help="directory with runtime logs")
    parser.add_argument("--rows", action="store_true", help="collect row-stream and transport runs")
    parser.add_argument("--tri", action="store_true", help="compare worker and input pool sizes")
    args = parser.parse_args()
    if args.tri:
        args.rows = True
    root = args.directory
    frames = []
    profiles = [
        ("horizontal", ["640x480", "800x600", "1920x1080", "640x481"]),
        ("four_bands", ["1920x1080", "640x481"]),
    ]
    if args.tri:
        profiles = [("swift_horizontal", profiles[0][1])] + [
            (name, ["1920x1080", "640x481"])
            for name in ("packed_3x10", "swift_2x6", "swift_3x8", "swift_3x6", "lead_2x6", "lead_3x6")]
    for variant, sizes in profiles:
        rows = parse(root / (variant + ".log"), sizes)
        frames.extend((variant, *r) for r in rows)
    if args.tri:
        rows = parse(root / "switch.log", ["640x480", "800x600"])
        frames.extend(("lead_3x6", *r) for r in rows)
    if args.rows and not args.tri and (root / "four_slots.log").is_file():
        rows = parse(root / "four_slots.log", ["1920x1080", "640x481"])
        frames.extend(("four_slots", *r) for r in rows)
    save(root / "parallel.csv", "variant", frames)
    if args.rows:
        results = []
        for line in (root / "transport.log").read_text().splitlines():
            if mode := re.fullmatch(r"workers=([1-4]) (long|short)", line):
                workers, pause = mode.groups()
            if check := re.fullmatch(r"PASS (\d+x\d+) backpressure=(\d+)", line):
                results.append((workers, pause, *check.groups(), "PASS"))
        assert len(results) == 24
        with (root / "transport.csv").open("w") as f:
            writer = csv.writer(f, lineterminator="\n")
            writer.writerow("workers pause resolution simultaneous_stalls byte_check".split())
            writer.writerows(results)
    else:
        repeat = parse(root / "repeat.log", ["1920x1080"]*2)
        save(root / "repeat.csv", "frame", [(i, *r) for i, r in enumerate(repeat, start=1)])
