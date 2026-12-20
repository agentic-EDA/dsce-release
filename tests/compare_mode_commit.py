"""Compare mode decisions, reconstruction and all held output transactions."""
import argparse
from pathlib import Path

from compare_rate_control import compare


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("previous", type=Path, help="previous mode_commit_impl.svh")
    parser.add_argument("packages", nargs="+", type=Path, help="dsce_case_config_pkg.sv files")
    parser.add_argument("--compact", action="store_true")
    args = parser.parse_args()
    compare("mode_commit", "mode_compare", args.previous, args.packages,
            ["-DDSCE_COMPACT_LINE_STORE"] if args.compact else [])
