"""Compare the substream mux with its predecessor under stalls and errors."""
import argparse
from pathlib import Path

from compare_rate_control import compare


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("previous", type=Path, help="previous substream_mux_impl.svh")
    parser.add_argument("packages", nargs="+", type=Path, help="dsce_case_config_pkg.sv files")
    args = parser.parse_args()
    compare("substream_mux", "mux_compare", args.previous, args.packages, ["-DDSCE_FIXED_SSP"])
