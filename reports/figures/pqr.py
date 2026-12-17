"""Read arch2code --diagram --depth 2 Graphviz output and draw the PQR result path."""
import re
import subprocess
import sys
from pathlib import Path

edges = re.findall(r'"([^"]+)" -> "([^"]+)" \[tooltip="pqr_result_if\(', Path(sys.argv[1]).read_text())
graph = ['digraph pqr {', 'graph [rankdir=LR bgcolor="white" pad=0.25 nodesep=0.23 ranksep=0.45]',
         'node [shape=box style="rounded,filled" fontname="DejaVu Sans" fontsize=13 margin="0.16,0.11" penwidth=1.2]',
         'edge [color="#54718a" arrowsize=0.65 penwidth=1.35]']
palette = [('#183855', 'white'), ('#12675f', 'white'), ('#d7f4eb', '#11473f'), ('#e3edf9', '#183855')]
front = {'pqr_c0_i0'}
for depth, (fill, ink) in enumerate(palette):
    if len(front) != [1, 1, 5, 5][depth]:
        raise ValueError(f'Unexpected PQR topology at depth {depth}')
    for name in sorted(front):
        label = name.replace('__', r'\n')
        graph.append(f'{name} [label="{label}" color="{fill}" fillcolor="{fill}" fontcolor="{ink}"]')
    following = set()
    for a, b in edges:
        src, dst = [x.rsplit("/", 1)[0].rsplit(".", 1)[1] for x in (a, b)]
        if src in front and depth < 3:
            graph.append(f'{src} -> {dst}')
            following.add(dst)
    front = following
subprocess.run(['dot', '-Tsvg', '-o', sys.argv[2]], input='\n'.join(graph + ['}']), text=True, check=True)
