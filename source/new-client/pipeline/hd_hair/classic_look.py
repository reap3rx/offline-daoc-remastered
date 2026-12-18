"""The classic head beside the HD head (and the body), for a race: <out>/<race>_cmp.glb.
  python classic_look.py <races dir> <out dir> race [race ...]"""
import sys, pathlib, numpy as np
sys.argv, args = sys.argv[:1] + ['x', 'x', 'x'], sys.argv
from build_hd_hair import Gltf
import importlib.util
spec = importlib.util.spec_from_file_location('ah', pathlib.Path(__file__).parent / 'allheads.py')
src = open(spec.origin).read().split("races_dir = pathlib.Path")[0]
ns = {}
exec(compile(src, 'allheads_head', 'exec'), ns)
GLB = ns['GLB']
races_dir, out = pathlib.Path(args[1]), pathlib.Path(args[2])
for race in args[3:]:
    g = Gltf(races_dir / race / 'figure.gltf')
    w = GLB(); w.g['nodes'] = []; w.g['scenes'] = [{'nodes': []}]
    ms = w.material('skin', (0.85, 0.68, 0.58, 1)); mb = w.material('body', (0.55, 0.47, 0.42, 1)); mc = w.material('classic', (0.6, 0.7, 0.85, 1))
    hd = g.geo('head__hd'); w.mesh('HD_head', hd['P'], hd['T'], ms)
    b = g.geo('body'); w.mesh('body', b['P'], b['T'], mb)
    c = g.geo('head'); cp = c['P'].copy(); cp[:, 0] += 16.0           # (the classic head 16" to the side)
    w.mesh('classic_head', cp, c['T'], mc)
    bp = b['P'].copy(); bp[:, 0] += 16.0; w.mesh('body2', bp, b['T'], mb)
    w.save_glb(out / f'{race}_cmp.glb')
    print(race, 'hd', len(hd['P']), 'classic', len(c['P']))
