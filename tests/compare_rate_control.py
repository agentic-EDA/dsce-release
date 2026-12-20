"""Replay the same randomized commands against a saved RC and the current RTL."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile

TESTS = Path(__file__).resolve().parent
RTL = TESTS.parent / "rtl/arch2code"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("previous", type=Path, help="previous rate_control_impl.svh")
    parser.add_argument("packages", nargs="+", type=Path, help="dsce_case_config_pkg.sv files")
    parser.add_argument("--compact", action="store_true", help="initialize RC at every slice boundary")
    args = parser.parse_args()
    compare("rate_control", "rc_compare", args.previous, args.packages,
            ["-DDSCE_COMPACT_LINE_STORE"] if args.compact else [])


def compare(block, bench, previous, packages, flags=()):
    if previous.read_bytes() == (RTL / f"user/{block}_impl.svh").read_bytes():
        raise ValueError("the reference and candidate implementations are identical")
    interface = RTL / "interfaces/rdy_vld/rdy_vld_if.sv"
    if not interface.exists():
        a2c = Path(os.environ.get("A2C_DIR", TESTS.parents[1] / "arch2code"))
        interface = a2c / "interfaces/rdy_vld/rdy_vld_if.sv"
    module = RTL / f"rtl/dsce_{block}.sv"
    old = module.read_text().replace(f"dsce_{block}", f"dsce_{block}_old")
    old = old.replace(f"../user/{block}_impl.svh", "previous.svh")
    for package in packages:
        print(package, flush=True)
        with tempfile.TemporaryDirectory() as work:
            Path(work, "previous.svh").write_bytes(previous.read_bytes())
            Path(work, "old.sv").write_text(old)
            subprocess.run([
                os.environ.get("VERILATOR_BIN", "verilator"), "--binary", "--timing", "-j", "4",
                "--top-module", bench, *flags, "-Wno-fatal", f"-I{module.parent}", "-I.",
                interface.resolve(), package.resolve(), RTL / "rtl/dsce_dsce_frame_package.sv",
                module, "old.sv", TESTS / f"{bench}.sv",
            ], cwd=work, check=True)
            subprocess.run([f"obj_dir/V{bench}"], cwd=work, check=True)


if __name__ == "__main__":
    main()
