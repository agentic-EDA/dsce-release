"""Emit an adapter mapping identical to the row-area flow plus its netlist."""
from pathlib import Path
from nangate import liberty
import sys
from area_r6 import script_for

out = Path(sys.argv[1]).resolve()
lib = liberty()
print("blackbox dsce_sram_256x8_1rw*\ndesign -save raw")
print(script_for("adapter", out/"adapter.json", lib))
print(f"write_verilog -noattr -noexpr {out}/adapter.v")
