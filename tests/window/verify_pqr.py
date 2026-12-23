"""Check intra-group PQR timing against matched frame and transaction evidence."""
import csv
from pathlib import Path

root = Path(__file__).resolve().parents[2] / "reports/evidence"


def rows(name):
    with (root / name).open() as f:
        return list(csv.DictReader(f))


def index(name):
    data = rows(name)
    result = {(r["variant"], r["pattern"]): r for r in data}
    assert len(result) == len(data)
    return result


old = index("mode/engine.csv")
runs = index("pqr-interval/engine.csv")
traces = rows("pqr-interval/transactions.csv")
assert len(runs) == 80 and len(traces) == 10
assert len({bytes.fromhex(r["sha256"]) for r in traces}) == 1
assert {r["variant"] for r in traces} == {v for v, _ in runs}
assert all(len(r["sha256"]) == 64 for r in traces)
for v in ("pack_mode", "prefetch", "burst_pqr", "pqr", "capture"):
    for suffix in ("", "-open"):
        ref = "pack_mode"+suffix
        patterns = [p for name,p in old if name == ref]
        assert len(patterns) == 8
        total = gaps = cycles = 0
        for p in patterns:
            r = runs[v+suffix, p]
            base = old[ref, p]
            for k in ("bytes", "decisions", "prev_reads", "flat_reads", "ich_busy", "flat_busy"):
                assert r[k] == base[k]
            if v == "pack_mode":
                assert r["cycles"] == base["cycles"]
            else:
                assert int(r["cycles"]) < int(base["cycles"])
            assert int(r["results"]) == 320*8*3
            assert int(r["gaps"]) == 8*(320*3-107)
            assert int(r["result_stalls"]) == 0
            assert int(r["span"]) >= int(r["gap_cycles"]) > 0
            assert int(r["gap_cycles"]) <= int(runs[ref, p]["gap_cycles"])
            if v == "capture":
                for k in ("cycles", "first_latency", "gap_cycles", "span", "retries"):
                    assert r[k] == runs["pqr"+suffix, p][k]
            total += int(r["cycles"])
            gaps += int(r["gaps"])
            cycles += int(r["gap_cycles"])
        print(v+suffix, total, f"{cycles/gaps:.4f} cycles/result")
