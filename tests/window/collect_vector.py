"""Summarize vector.sh or feedback.sh output without storing raw traces or host paths."""
from collections import Counter
import csv
import hashlib
from pathlib import Path
from statistics import mean, median
import sys

if len(sys.argv) != 3 and sys.argv[3:] not in (["feedback"], ["compact"], ["packed"], ["tri"]):
    sys.exit("usage: collect_vector.py TRACE_DIR OUTPUT_DIR [feedback|compact|packed|tri]")
src, dst = map(Path, sys.argv[1:3])
feedback = len(sys.argv) == 4
dst.mkdir(exist_ok=True, parents=True)
variants = ["vector", "vector-open", "vector-stall"]
channels = "ich bp mode pqr flat_rsp writes left rate stream0 stream1 stream2".split()

if feedback:
    variants = ["vector", "lookup", "commit", "credit", "feedback",
                "vector-open", "feedback-open", "vector-stall", "feedback-stall"]
    channels += ["ich_req", "rate_rsp", "mode_setup", "commit_rsp"]
reference = "vector" if feedback else "group"
if sys.argv[3:] == ["compact"]:
    reference = "feedback"
    variants = ["feedback", "local_recon", "flat_burst", "shared_orig", "compact",
                "history", "feedback-open", "history-open", "feedback-stall", "history-stall"]

if sys.argv[3:] == ["packed"]:
    reference = "history"
    variants = ["history", "dense", "packed", "history-open", "packed-open",
                "history-stall", "packed-stall"]

if sys.argv[3:] == ["tri"]:
    reference = "packed"
    variants = ["packed", "tuple", "bp_tuple", "parallel", "flow", "launch", "baseflow", "swift", "lead",
                "packed-open", "lead-open", "packed-stall", "lead-stall"]


def save(name, header, rows):
    with (dst/(name+".csv")).open("w") as f:
        out = csv.writer(f, lineterminator="\n")
        out.writerow(header.split())
        out.writerows(rows)


engine, cadence, streams, stages = [], [], [], []
for v in variants:
    def lines(suffix):
        return (src/f"{v}.{suffix}").read_text().splitlines()

    for detail in zip(lines("csv"), lines("ii"), lines("poll"), strict=True):
        engine.append([v, *",".join(detail).split(",")])
    intervals = list(map(int, lines("groups")))
    cadence.append([v, len(intervals), min(intervals), median(intervals),
                    f"{mean(intervals):.6f}", max(intervals)])
    for ch in channels:
        data = (src/f"{v}.{ch}").read_bytes()
        assert data and data == (src/f"{reference}.{ch}").read_bytes()
        streams.append([v, ch, data.count(b"\n"), hashlib.sha256(data).hexdigest()])
    total, waiting = Counter(), Counter()
    with (src/f"{v}-stages.csv").open() as f:
        for pattern, stage, cycles, wait in csv.reader(f):
            total[int(stage)] += int(cycles)
            waiting[int(stage)] += int(wait)
    stages.extend([v, i, total[i], waiting[i]] for i in range(41))

save("engine", "variant pattern cycles prev_reads flat_reads ich_busy flat_busy bytes results "
     "first_latency span gaps gap_cycles result_stalls source_wait decisions retries held", engine)
save("cadence", "variant count min median mean max", cadence)
save("transactions", "variant channel count sha256", streams)
save("stages", "variant stage cycles waiting", stages)
