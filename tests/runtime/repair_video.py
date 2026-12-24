"""Recheck the synchronous-reset scheduler on eight complete frames."""
import csv
from pathlib import Path
import sys
from acceptance import FIELDS, RUNS, extract, verify

SUBSET = {"reset":["640x480"], **{name: RUNS[name] for name in ("deep","raster","switch")}}
ROOT = Path(__file__).resolve().parents[2]/"reports/evidence"


def compare(rows):
    verify(rows, SUBSET)
    with (ROOT/"integration/frames.csv").open() as f:
        reference = {(r["run"],r["frame"]): r for r in csv.DictReader(f)}
    for row in rows:
        original = reference[row["run"], row["frame"]]
        for field in FIELDS:
            if field != "host_seconds":
                assert row[field] == original[field], (row["run"],row["frame"],field)
    print("Matched all eight traces against the original frame counters")


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("verification requires assertions")
    if len(sys.argv) == 2:
        root = Path(sys.argv[1])
        data = list(extract(root,SUBSET))
        compare(data)
        with (root/"video.csv").open("w") as f:
            w = csv.DictWriter(f, fieldnames=FIELDS, lineterminator="\n")
            w.writeheader()
            w.writerows(data)
    else:
        with (ROOT/"repair/video.csv").open() as f:
            compare(list(csv.DictReader(f)))
