"""The classic hair under each helm type (figure.json helm_hair: the morph each style takes under a type-1/2/3 helm,
squeezed so it doesn't poke through): the old styles as they sit under each type, for fitting the HD hair."""
import json, sys
from pathlib import Path
import numpy as np
from build_hd_hair import Gltf
races_dir = Path(sys.argv[1]); out = Path(sys.argv[2])
res = {}
for race in sys.argv[3:]:
    rd = races_dir / race
    meta = json.loads((rd / 'figure.json').read_text(encoding='utf-8'))
    g = Gltf(rd / 'figure.gltf')
    for node, morphs in meta.get('helm_hair', {}).items():
        geo = g.geo(node, targets=True)
        if geo is None:
            continue
        res[f'{race}__{node}__P'] = geo['P']
        for t, name in morphs.items():
            if name in geo['targets']:
                res[f'{race}__{node}__t{t}'] = geo['targets'][name]
np.savez_compressed(out, **res)
print('saved', len(res), list(res)[:6])
