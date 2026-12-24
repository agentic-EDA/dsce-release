"""Bind nine identical RTL pairs to the real adapter. Preserve R6 LEF names."""
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
with (root/"integrated.v").open("w") as out:
    for name, expected in [("pair", 38), ("adapter", 162)]:
        macros = pairs = 0
        with (root/(name+".v")).open() as f:
            for line in f:
                # slang names each specialization after the hierarchical instance.
                if "dsce_sram_256x8_1rw$" in line:
                    line, n = re.subn(r"^(\s*)\\dsce_sram_256x8_1rw\$\S+ ", r"\1dsce_sram_256x8_1rw ", line)
                    macros += n
                if "dsce_frame_synth_top$" in line:
                    line, n = re.subn(r"^(\s*)\\dsce_frame_synth_top\$\S+ ", r"\1pair_top ", line)
                    pairs += n
                out.write(line)
        assert macros == expected and pairs == (9 if name=="adapter" else 0), (name, macros, pairs)
