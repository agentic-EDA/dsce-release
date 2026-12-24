"""Screen adapter drivers before full STA. This port-only probe cannot qualify timing."""
from pathlib import Path
import sys

src, probe = map(Path, sys.argv[1:])
probe.mkdir(exist_ok=True)
assert src.resolve() != probe.resolve()
with (src/"integrated.v").open() as f, (probe/"integrated.v").open("w") as g:
    for line in f:
        if line.startswith("module pair_top("):
            g.write(line)
            for port in f:
                if not port.startswith(("  input ", "  wire ", "  output ")):
                    break
                if port.startswith(("  input ", "  output ")):
                    g.write(port)
            g.write("endmodule\n")
        if line.startswith("module dsce_runtime("):
            g.write(line)
            g.writelines(f)
            break
    else:
        raise ValueError("Missing adapter")
