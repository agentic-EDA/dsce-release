"""Collect or verify multi-frame RGB24 runs without publishing raw logs."""
import argparse
import csv
from pathlib import Path

RUNS = {"full": ["1920x1080"]*2, "burst": ["1920x1080"]*3,
        "slow": ["1920x1080"]*2, "raster": ["1920x1080"]*2,
        "heavy": ["1920x1080"]*2,
        "switch": ["640x480","640x481","1920x1080","640x480"],
        "deep": ["640x481"], "reset": ["640x480", "800x600"]}
FIELDS = ("run size frame cycles finish interval bytes beats input_stalls "
          "longest_input_stall output_stalls peak_pixels host_seconds").split()


def extract(root, runs=RUNS):
    for name, sizes in runs.items():
        lines = (root/(name+".log")).read_text().splitlines()
        assert [s.split()[1] for s in lines if s.startswith("PASS ")] == sizes
        if name == "reset":
            assert "RESET 640x480 partial=45 held=16" in lines
        if name == "deep":
            assert any(s.startswith("RESET 640x481 ") and s.endswith(" held=16") for s in lines)
            assert any(s.startswith("ABORT bytes=") and int(s.split("=")[1]) >= 1024 for s in lines)
        for s in lines:
            if s.startswith("FRAME,"):
                row = dict(zip(FIELDS, [name, *s.split(",")[1:]], strict=True))
                w, h = map(int, row["size"].split("x"))
                assert f"PASS {row['size']} samples={w*h*3} bytes={row['bytes']} cycles={row['cycles']}" in lines
                yield row


def verify(rows, runs=RUNS):
    assert len(rows) == sum(map(len, runs.values()))
    for name, sizes in runs.items():
        frames = [row for row in rows if row["run"] == name]
        assert [r["size"] for r in frames] == sizes
        prev = 0
        for i, r in enumerate(frames, 1):
            n = {k: int(r[k]) for k in FIELDS[2:-1]}
            assert n["frame"] == i and float(r["host_seconds"]) > 0
            assert n["bytes"] == {"1920x1080":2073732, "640x481":312452, "640x480":307332, "800x600":576132}[r["size"]]
            assert n["bytes"] == 8*n["beats"]-4
            assert n["finish"]-prev == n["interval"]
            # Two status clocks and one config edge between first-valid samples.
            extra = 2 if prev else (18 if name == "reset" else 0)
            assert n["interval"] == n["cycles"] + extra
            assert n["cycles"] > n["input_stalls"] >= n["longest_input_stall"] >= 0
            assert n["output_stalls"] > 0
            if name in ("full","reset","deep","switch"):
                assert n["peak_pixels"] == 0
            else:
                assert n["peak_pixels"] > 0
            if name in ("raster", "heavy"):
                assert n["input_stalls"] == 0 and n["peak_pixels"] == 1
                assert n["finish"]*60 <= i*250000000
            if name == "full":
                assert n["interval"]*60 <= 250000000
            prev = n["finish"]
            print(name, i, n["finish"], n["interval"], n["peak_pixels"],
                  "deadline", n["finish"]*60 <= i*250000000)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--logs", type=Path)
    parser.add_argument("--csv", type=Path, default=Path(__file__).resolve().parents[2] /
                        "reports/evidence/integration/frames.csv")
    args = parser.parse_args()
    if args.logs:
        records = list(extract(args.logs))
        verify(records)
        with args.csv.open("w") as f:
            writer = csv.DictWriter(f, fieldnames=FIELDS, lineterminator="\n")
            writer.writeheader()
            writer.writerows(records)
    else:
        with args.csv.open() as f:
            verify(list(csv.DictReader(f)))
