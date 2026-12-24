"""Save the first reported OpenSTA path of each type, without job metadata."""
from pathlib import Path
import re
import sys

root = Path(sys.argv[1])
for scope, tag, kinds in [("pair_top", "pair", ("max", "min", "reg")),
                          ("dsce_runtime", "top", ("max", "min"))]:
    for kind in kinds:
        src = root/scope/(kind+".rpt")
        path = src.read_text().split("Startpoint:", 2)[1]
        assert "Endpoint:" in path and "slack (" in path
        text = "Startpoint:" + path.rstrip()
        assert not re.search(r"/(home|tmp|mnt)/|dsce-runs", text)
        (root/f"{tag}-{kind}.rpt").write_text("\n".join(s.rstrip() for s in text.splitlines())+"\n")
