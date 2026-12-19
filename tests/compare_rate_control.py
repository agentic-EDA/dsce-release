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
    args = parser.parse_args()
    if args.previous.read_bytes() == (RTL / "user/rate_control_impl.svh").read_bytes():
        parser.error("the reference and candidate implementations are identical")
    interface = RTL / "interfaces/rdy_vld/rdy_vld_if.sv"
    if not interface.exists():
        a2c = Path(os.environ.get("A2C_DIR", TESTS.parents[1] / "arch2code"))
        interface = a2c / "interfaces/rdy_vld/rdy_vld_if.sv"
    module = RTL / "rtl/dsce_rate_control.sv"
    old = module.read_text().replace("dsce_rate_control", "dsce_rate_old")
    old = old.replace("../user/rate_control_impl.svh", "previous.svh")
    for package in args.packages:
        print(package, flush=True)
        with tempfile.TemporaryDirectory() as work:
            Path(work, "previous.svh").write_bytes(args.previous.read_bytes())
            Path(work, "old.sv").write_text(old)
            subprocess.run([
                os.environ.get("VERILATOR_BIN", "verilator"), "--binary", "--timing", "-j", "4",
                "--top-module", "rc_compare", "-Wno-fatal", f"-I{module.parent}", "-I.",
                interface.resolve(), package.resolve(), RTL / "rtl/dsce_dsce_frame_package.sv",
                module, "old.sv", TESTS / "rc_compare.sv",
            ], cwd=work, check=True)
            subprocess.run(["obj_dir/Vrc_compare"], cwd=work, check=True)


if __name__ == "__main__":
    main()
