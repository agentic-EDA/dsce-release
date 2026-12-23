#!/usr/bin/env bash
# Same eight fixtures for every variant. Reject any per-channel mismatch.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$(realpath "${1:?short-frame vectors}")
for v in capture group front writeback ssp; do
    for suffix in "" -open; do
        unset DSCE_NO_STALLS
        if [[ $suffix ]]; then export DSCE_NO_STALLS=1; fi
        DSCE_TRACE=1 bash tests/window/run.sh "$root" "$v" >"$root/$v$suffix.log" 2>&1 || {
            tail "$root/$v$suffix.log" >&2
            exit 1
        }
        for ext in ich bp mode pqr flat_rsp writes left rate stream0 stream1 stream2; do
            test -s "$root/$v$suffix.$ext"
            cmp "$root/capture$suffix.$ext" "$root/$v$suffix.$ext"
        done
        echo PASS "$v$suffix"
    done
done
unset DSCE_NO_STALLS
DSCE_GROUP_STALL=1 DSCE_TRACE=1 bash tests/window/run.sh "$root" group >"$root/group-stall.log" 2>&1
for ext in ich bp mode pqr flat_rsp writes left rate stream0 stream1 stream2; do
    cmp "$root/capture.$ext" "$root/group-stall.$ext"
done
echo PASS group-stall
