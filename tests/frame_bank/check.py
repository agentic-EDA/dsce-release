"""Audit example banks or simulate an exported frame grid with Verilator."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--frame-only", action="store_true",
                    help="simulate CASE_PACKAGE as exported, without the 96x64 synthesis audit")
parser.add_argument("--band-stream", action="store_true", help="test two-slice CBR slot reuse")
args = parser.parse_args()
if args.band_stream and not args.frame_only:
    parser.error("--band-stream requires --frame-only")

here = Path(__file__).resolve().parent
rtl = here.parents[1] / "rtl/arch2code"
config = Path(os.environ.get("CASE_PACKAGE", rtl / "example-config/dsce_case_config_pkg.sv"))
iface = Path(os.environ.get("A2C_DIR", rtl)) / "interfaces/rdy_vld/rdy_vld_if.sv"
with tempfile.TemporaryDirectory() as tmp:
    work = Path(tmp)
    sources = [str(iface.resolve()), "config.sv", str(rtl / "rtl/dsce_dsce_frame_package.sv"),
               str(rtl / "rtl/dsce_frame_output.sv"), str(here / "frame_probe.sv")]
    inc = "-I" + str(rtl / "rtl")
    # Keep project paths out of the Yosys command language.
    for name, path in (("design", rtl), ("test", here), ("iface.sv", iface.resolve())):
        (work / name).symlink_to(path)
    text = config.read_text()
    if args.frame_only:
        modes = [int(re.search(r"DSC_VBR_ENABLE = ([01]);", text)[1])]
    else:
        if "DSC_VBR_ENABLE = 0;" not in text:
            raise ValueError("Expected the example CBR package")
        modes = (0, 1)
    for mode in modes:
        if args.frame_only:
            (work / "config.sv").write_text(text)
            subprocess.run(["verilator", "--binary", "--timing", "-j", "4", "--top", "raster_test",
                            "-Wno-fatal", inc, *sources[:3], str(rtl / "rtl/dsce_frame_input.sv"),
                            str(here / "raster_test.sv")], cwd=work, check=True)
            subprocess.run(["obj_dir/Vraster_test"], cwd=work, check=True)
        else:
            (work / "config.sv").write_text(text.replace("DSC_VBR_ENABLE = 0;", f"DSC_VBR_ENABLE = {mode};"))
            script = ("read_slang --top frame_probe -Idesign/rtl iface.sv config.sv "
                      "design/rtl/dsce_dsce_frame_package.sv design/rtl/dsce_frame_output.sv test/frame_probe.sv")
            script += '; proc; opt; memory_dff; memory_collect; opt_mem; opt_clean; write_json mem.json'
            subprocess.run(["yosys", "-Q", "-m", "slang", "-p", script], cwd=work, check=True)
            cells = json.loads((work / "mem.json").read_text())["modules"]["frame_probe"]["cells"]
            banks = {}
            sizes = []
            for name, cell in cells.items():
                if cell["type"] == "$mem_v2" and "frame_chunk_sizes" in name:
                    sizes.append(tuple(int(cell["parameters"][k], 2)
                                       for k in ("SIZE", "WIDTH", "RD_PORTS", "WR_PORTS")))
                if cell["type"] == "$mem_v2" and "frame_payload_bank" in name:
                    banks[name] = tuple(int(cell["parameters"][k], 2)
                                        for k in ("SIZE", "WIDTH", "RD_PORTS", "WR_PORTS"))
            if len(banks) != 16 or any(d != 408 or w != 8 or r != 1 or p != 1
                                      for d, w, r, p in banks.values()):
                raise SystemExit(f"Payload memory constraint failed: {banks}")
            if sizes != ([(192, 16, 1, 2)] if mode else []):
                raise SystemExit(f"Row size memory constraint failed: {sizes}")
            print(f"PASS vbr={mode} banks={banks} sizes={sizes}", flush=True)
        subprocess.run(["verilator", "--binary", "--timing", "-j", "4", "--top", "frame_test",
                        "-Wno-fatal", inc, *(["-DDSCE_BAND_STREAM"] if args.band_stream else []),
                        *sources, str(here / "frame_test.sv")], cwd=work, check=True)
        subprocess.run(["obj_dir/Vframe_test"], cwd=work, check=True)
        subprocess.run(["obj_dir/Vframe_test", "+dual_meta"], cwd=work, check=True)
        subprocess.run(["obj_dir/Vframe_test", "+reset_output"], cwd=work, check=True)
        if not mode:
            subprocess.run(["obj_dir/Vframe_test", "+dual_meta", "+bad_size"], cwd=work, check=True)
