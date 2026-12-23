"""Reconcile physical bank counts, transport stress and actual reference frames."""
import csv
from pathlib import Path
from check_banks import striped_banks

root = Path(__file__).resolve().parents[2] / "reports/evidence/vector"


def read(name):
    with (root / (name + ".csv")).open() as f:
        return list(csv.DictReader(f))


for workers in (1, 4):
    fields = ("depth", "width", "reads", "writes")
    banks = read(f"banks{workers}")
    actual = {(r["owner"], r["bank"]): tuple(int(r[k]) for k in fields) for r in banks}
    assert len(banks) == len(actual) == 28 * workers
    assert actual == striped_banks(workers)
    bits = sum(d*w for (owner, _), (d, w, _, _) in actual.items() if owner == "runtime")
    assert bits == (105*8192 + 6)*workers

stress = read("transport")
assert len(stress) == 24
assert {(int(r["workers"]), r["pause"], r["resolution"]) for r in stress} == {
    (n, m, size) for n in range(1, 5) for m in ("short", "long")
    for size in ("640x481", "800x600", "1920x1080")}
for r in stress:
    assert r["byte_check"] == "PASS"
    if r["pause"] == "long":
        assert int(r["simultaneous_stalls"]) > 0

serial = {r["resolution"]: r for r in read("runtime") if r["variant"] in ("combined", "gaps")}
rows = read("parallel")
assert len(rows) == 6
assert {(r["variant"], r["resolution"]) for r in rows} == {
    ("horizontal", size) for size in serial} | {
    ("four_bands", size) for size in ("640x481", "1920x1080")}
for row in rows:
    size = row["resolution"]
    baseline = serial[size]
    for key in ("samples", "bytes", "reference_stream"):
        assert row[key] == baseline[key]
    cycles = int(row["cycles"])
    assert 0 < int(row["overlap"]) < int(row["samples"])//3 <= cycles
    if size == "1920x1080":
        assert cycles < int(baseline["cycles"])
    print(row["variant"], size, cycles, f'{int(baseline["cycles"])/cycles:.3f}x',
          f"{250e6/cycles:.3f} fps at 250 MHz")
