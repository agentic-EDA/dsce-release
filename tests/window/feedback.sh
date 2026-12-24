#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$(realpath "${1:?short-frame vectors}")
unset DSCE_NO_STALLS DSCE_GROUP_STALL DSCE_RESTART
export DSCE_FEEDBACK_STALL=1
profiles=(vector feedback lookup commit credit)
reference=vector
candidate=feedback
if [[ ${2:-} == compact ]]; then
    profiles=(feedback history compact local_recon flat_burst shared_orig)
    reference=feedback
    candidate=history
fi
if [[ ${2:-} == packed ]]; then
    profiles=(history dense packed)
    reference=history
    candidate=packed
fi
if [[ ${2:-} == tri ]]; then
    profiles=(packed tuple bp_tuple parallel flow launch baseflow swift lead)
    reference=packed
    candidate=lead
fi
for profile in "${profiles[@]}"; do
    for suffix in "" -open -stall; do
        if [[ $profile != "$reference" && $profile != "$candidate" && -n $suffix ]]; then continue; fi
        unset DSCE_NO_STALLS DSCE_GROUP_STALL
        if [[ $suffix == -open ]]; then export DSCE_NO_STALLS=1; fi
        if [[ $suffix == -stall ]]; then export DSCE_GROUP_STALL=1; fi
        v=$profile$suffix
        DSCE_TRACE=1 bash tests/window/run.sh "$root" "$profile" >"$root/$v.log" 2>&1 || {
            tail "$root/$v.log" >&2
            exit 1
        }
        for ext in ich bp mode pqr flat_rsp writes left rate stream0 stream1 stream2 ich_req rate_rsp mode_setup commit_rsp; do
            test -s "$root/$v.$ext"
            cmp "$root/$reference.$ext" "$root/$v.$ext"
        done
        echo "PASS $v"
    done
done
(
    cd "$root"
    DSCE_RESTART=1 "$candidate-stall/Vprobe" flat ramp checker repeat edge random mixed random2 \
        >restart.csv 2>restart-stages.csv
    cmp "$candidate-stall.csv" restart.csv
    echo "PASS restart"
)
