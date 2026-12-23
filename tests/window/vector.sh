#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$(realpath "${1:?short-frame vectors}")
for suffix in "" -open -stall; do
    unset DSCE_NO_STALLS DSCE_GROUP_STALL
    if [[ $suffix == -open ]]; then export DSCE_NO_STALLS=1; fi
    if [[ $suffix == -stall ]]; then export DSCE_GROUP_STALL=1; fi
    for v in group vector; do
        if [[ $v == group && ${REUSE_GROUP:-0} == 1 ]]; then continue; fi
        DSCE_TRACE=1 bash tests/window/run.sh "$root" "$v" >"$root/$v$suffix.log" 2>&1 || {
            tail "$root/$v$suffix.log" >&2
            exit 1
        }
    done
    for ext in ich bp mode pqr flat_rsp writes left rate stream0 stream1 stream2; do
        test -s "$root/group$suffix.$ext"
        cmp "$root/group$suffix.$ext" "$root/vector$suffix.$ext"
    done
    echo PASS "vector$suffix"
done
