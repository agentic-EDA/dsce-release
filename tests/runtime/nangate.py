"""Resolve the same typical corner in development and in the release snapshot."""
from hashlib import sha256
import os
from pathlib import Path
import subprocess
import sys


def liberty():
    cfg = Path("synth/g6_targets.yaml")
    if cfg.is_file():
        return subprocess.check_output(
            [sys.executable, "tests/window/liberty.py", cfg], text=True).strip()
    root = Path(os.environ["NANGATE45_ROOT"]).resolve()
    lib = root/"lib/NangateOpenCellLibrary_typical.lib"
    expected = "8d540a4d4cf6d09d27c87ad067857a9c0c2eeb023ab7a56e058cd3113db4e9b1"
    if sha256(lib.read_bytes()).hexdigest() != expected:
        raise ValueError("Expected the Nangate45 typical Liberty used for the runtime measurements")
    return str(lib)


if __name__ == "__main__":
    print(liberty())
