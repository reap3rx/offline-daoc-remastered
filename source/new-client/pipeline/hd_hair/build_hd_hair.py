"""The HD hair styles (claude 2026-12-15, owner: "build new ones that are perfectly fitted to the HD head and can much
better have the movement and collisions we're looking for"): grown on each race's HD head by hairgen.py (styles.py),
written beside the race's figure as hd_hair.gltf (one skinned mesh per style, on the head bone) and hd_hair.json (the
styles, their physics locks, the hair colours' tints). The strand atlas is shared: content/characters/hd_hair/.

    python build_hd_hair.py <races folder> <race> [<race> ...]

The hairline is the celt woman's (cel_f), carried to every race through the HD heads' shared MakeHuman layout.
Each style also carries:
  - the face sliders that reach the hair (hx_*, the skin's move under each point, fading off the skin)
  - the creator's Length and Volume (hf_len / hf_len_s, hf_volume / hf_volume_s: the style grown longer / shorter,
    fuller / flatter - the same mesh, so a morph)
  - per vertex its physics lock (UV2) for hair_sim.gd.
"""
import base64, json, sys
from pathlib import Path
import numpy as np
from scipy.spatial import cKDTree

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / 'hd_head'))
import hairgen, hairtex, hdexport  # noqa: E402

CT = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
NC = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16}
HAIR_REACH = 2.6          # inches off the skin a hair point still takes the skin's move (hd_head.py)


class Gltf:
    def __init__(self, path):
        self.path = Path(path)
        self.g = json.loads(self.path.read_text(encoding='utf-8'))
        self.b = []
        for b in self.g['buffers']:
            u = b['uri']
            self.b.append(base64.b64decode(u.split(',', 1)[1]) if u.startswith('data:') else (self.path.parent / u).read_bytes())

    def _view(self, bvi, ctype, n, count, off=0):
        bv = self.g['bufferViews'][bvi]
        dt = CT[ctype]
        o = bv.get('byteOffset', 0) + off
        st = bv.get('byteStride', 0)
        isz = np.dtype(dt).itemsize * n
        raw = self.b[bv['buffer']]
        if st and st != isz:
            return np.frombuffer(raw, np.uint8, st * count, o).reshape(count, st)[:, :isz].copy().view(dt).reshape(count, n)
        return np.frombuffer(raw, dt, count * n, o).reshape(count, n)

    def acc(self, i):
        a = self.g['accessors'][i]
        n = NC[a['type']]
        if 'bufferView' in a:
            out = self._view(a['bufferView'], a['componentType'], n, a['count'], a.get('byteOffset', 0)).astype(np.float64)
        else:
            out = np.zeros((a['count'], n))
        sp = a.get('sparse')
        if sp:
            idx = self._view(sp['indices']['bufferView'], sp['indices']['componentType'], 1, sp['count'],
                             sp['indices'].get('byteOffset', 0)).reshape(-1).astype(np.int64)
            val = self._view(sp['values']['bufferView'], a['componentType'], n, sp['count'], sp['values'].get('byteOffset', 0))
            out = out.copy()
            out[idx] = val
        return out

    def node(self, name):
        return next((n for n in self.g['nodes'] if n.get('name') == name), None)

    def geo(self, name, targets=False):
        n = self.node(name)
        if n is None or 'mesh' not in n:
            return None
        mesh = self.g['meshes'][n['mesh']]
        P, T, UV, TG = [], [], [], {}
        o = 0
        names = mesh.get('extras', {}).get('targetNames', [])
        for p in mesh['primitives']:
            pos = self.acc(p['attributes']['POSITION'])
            P.append(pos)
            T.append(self.acc(p['indices']).reshape(-1, 3).astype(np.int64) + o)
            UV.append(self.acc(p['attributes']['TEXCOORD_0']) if 'TEXCOORD_0' in p['attributes'] else np.zeros((len(pos), 2)))
            if targets:
                for k, t in zip(names, p.get('targets', [])):
                    TG.setdefault(k, []).append(self.acc(t['POSITION']))
            o += len(pos)
        out = dict(P=np.concatenate(P), T=np.concatenate(T), UV=np.concatenate(UV))
        if targets:
            out['targets'] = {k: np.concatenate(v) for k, v in TG.items()}
        return out


def head_of(race_dir):
    g = Gltf(race_dir / 'figure.gltf')
    hd = g.geo('head__hd', targets=True)
    eyes = g.geo('head__hd_eyes')
    body = g.geo('body')
    skin = g.g['skins'][0]
    jn = [g.g['nodes'][j].get('name', '') for j in skin['joints']]
    ibm = g.acc(skin['inverseBindMatrices']).reshape(-1, 4, 4)
    hj = jn.index('Bip01 Head')
    z = {'head__hd__P': hd['P'], 'head__hd__T': hd['T'], 'head__hd__UV': hd['UV'], 'head__hd_eyes__P': eyes['P'],
         'body__P': body['P'], 'body__T': body['T']}
    return hairgen.Head(z), hd, ibm[hj].astype(np.float32)


def carry_names():
    try:
        from hd_sliders import SLIDERS
        return {f'hx_{s[0]}{sg}' for s in SLIDERS if s[4] == 'hair' for sg in '-+'}
    except Exception as e:                                    # (no slider list: every hx_ shape the head has)
        print('hd_sliders not found:', e)
        return None


def face_morphs(P, hd, carry):
    """Each hair point as the skin under it moves, for the sliders that reach the hair."""
    S = hd['P']
    dist, j = cKDTree(S).query(P)
    w = 1 - np.clip((dist - 0.4) / (HAIR_REACH - 0.4), 0, 1)
    out = {}
    for name, d in hd['targets'].items():
        if not name.startswith('hx_') or (carry is not None and name not in carry):
            continue
        dq = d[j] * w[:, None]
        if np.abs(dq).max() < 0.02:
            continue
        out[name] = dq
    return out


def lin_mean(img):
    """Mean colour in linear light over the covered texels (alpha over half)."""
    rgb = img[..., :3].astype(np.float64)
    a = img[..., 3] > 0.5 if img.shape[2] == 4 else np.ones(img.shape[:2], bool)
    a &= rgb.max(-1) > 0.02
    return (rgb[a] ** 2.2).mean(0) if a.any() else None


def tints(race_dir, meta, atlas):
    """The race's hair colours on our grey strands: each colour's own texture x its tint, averaged as the GPU sees it,
    over our strands' average (import_hair.colours_for)."""
    import cv2
    tex_dir = race_dir.parent.parent / 'fig3_textures' / 'x4plus'
    ours = lin_mean(atlas[:, :atlas.shape[1] * 4 // hairgen.ATLAS])
    base = next((s for s in meta['hair_styles'] if s.get('node') and s['colours'] and 'rgb' in s['colours'][0]), None)
    out = []
    for c in (base['colours'] if base else []):
        im = cv2.imread(str(tex_dir / (str(c['tex']).lower() + '.png')), cv2.IMREAD_UNCHANGED)
        theirs = None
        if im is not None:
            im = cv2.resize(im, (256, 256), interpolation=cv2.INTER_AREA)
            rgba = np.dstack([im[..., :3][..., ::-1], im[..., 3] if im.shape[2] == 4 else np.full(im.shape[:2], 255)]) / 255
            theirs = lin_mean(rgba)
        if theirs is None or ours is None:
            t = [round(float(x) / 0.55, 4) for x in c['rgb']]
        else:
            want = theirs * np.array(c.get('tint', [1, 1, 1]), np.float64) ** 2.2
            t = [round(float(np.clip(x, 0, 3)), 4) for x in (want / np.maximum(ours, 1e-4)) ** (1 / 2.2)]
        out.append({'tex': 'hd_hair', 'tint': t, 'rgb': c['rgb']})
    return out


class Writer:
    def __init__(self):
        self.g = {'asset': {'version': '2.0', 'generator': 'build_hd_hair.py'}, 'scene': 0, 'scenes': [{'nodes': []}],
                  'nodes': [], 'meshes': [], 'skins': [], 'accessors': [], 'bufferViews': [], 'buffers': []}
        self.data = bytearray()

    def acc(self, arr, ctype, typ, target=None, minmax=False):
        arr = np.ascontiguousarray(arr)
        raw = arr.tobytes()
        while len(self.data) % 4:
            self.data.append(0)
        bv = {'buffer': 0, 'byteOffset': len(self.data), 'byteLength': len(raw)}
        if target:
            bv['target'] = target
        self.data += raw
        self.g['bufferViews'].append(bv)
        a = {'bufferView': len(self.g['bufferViews']) - 1, 'componentType': ctype, 'count': int(len(arr)), 'type': typ}
        if minmax:
            a['min'] = arr.min(0).tolist(); a['max'] = arr.max(0).tolist()
        self.g['accessors'].append(a)
        return len(self.g['accessors']) - 1

    def sparse_vec3(self, d, eps=0.002):
        """A morph's moves as a sparse accessor (only the points that move)."""
        d = np.asarray(d, np.float32)
        idx = np.where(np.abs(d).max(1) > eps)[0].astype(np.uint32)
        if len(idx) > 0.6 * len(d):
            return self.acc(d, 5126, 'VEC3', None, True)
        if len(idx) == 0:
            idx = np.array([0], np.uint32)
        a = {'componentType': 5126, 'count': int(len(d)), 'type': 'VEC3', 'min': d.min(0).tolist(), 'max': d.max(0).tolist()}
        ii = self.acc(idx, 5125, 'SCALAR'); vi = self.acc(d[idx], 5126, 'VEC3')
        a['sparse'] = {'count': int(len(idx)), 'indices': {'bufferView': self.g['accessors'][ii]['bufferView'], 'componentType': 5125},
                       'values': {'bufferView': self.g['accessors'][vi]['bufferView']}}
        self.g['accessors'].append(a)
        return len(self.g['accessors']) - 1

    def save(self, path):
        path = Path(path)
        binp = path.with_suffix('.bin')
        binp.write_bytes(bytes(self.data))
        self.g['buffers'] = [{'byteLength': len(self.data), 'uri': binp.name}]
        path.write_text(json.dumps(self.g), encoding='utf-8')


def write_race(race_dir, ref, carry, atlas):
    race = race_dir.name
    meta = json.loads((race_dir / 'figure.json').read_text(encoding='utf-8'))
    head, hd, ibm = head_of(race_dir)
    if ref is not None:
        head.adopt_hairline(ref)
    w = Writer()
    # the head bone: one joint, at its rest (the inverse of its bind), so the skin binds as the figure's does
    w.g['nodes'].append({'name': 'Bip01 Head', 'matrix': np.linalg.inv(ibm.T).T.reshape(-1).tolist()})
    w.g['skins'].append({'joints': [0], 'inverseBindMatrices': w.acc(ibm.reshape(1, 16), 5126, 'MAT4')})
    w.g['scenes'][0]['nodes'].append(0)
    styles = []
    g = Gltf(race_dir / 'figure.gltf')
    by_label = {st['label']: st['node'] for st in meta['hair_styles'] if st.get('node')}
    jobs = []
    for key, label, jpath, races, opts in hdexport.HAND:
        if race in races and (HERE / jpath).exists():
            jobs.append((key, label, 'hand', (HERE / jpath, opts)))
    if not jobs or '--traced' in sys.argv:
        for key, label, src, hints, races in hdexport.TRACED:
            if race in races and src in by_label:
                jobs.append((key, label, src, hints))
    for key, label, src, hints in jobs:
        slide = src == 'hand'
        if slide:
            A, locks, morphs, _ = hdexport.hand_data(head, key, str(hints[0]), hints[1])
        else:
            old = g.geo(by_label[src])
            if old is None:
                continue
            A, locks, morphs = hdexport.traced_data(head, key, old, hints)
        morphs.update(face_morphs(A['P'], hd, carry))
        n = len(A['P'])
        attrs = {'POSITION': w.acc(A['P'].astype(np.float32), 5126, 'VEC3', 34962, True),
                 'NORMAL': w.acc(A['N'].astype(np.float32), 5126, 'VEC3', 34962),
                 'TANGENT': w.acc(A['TAN'].astype(np.float32), 5126, 'VEC4', 34962),
                 'TEXCOORD_0': w.acc(A['UV'].astype(np.float32), 5126, 'VEC2', 34962),
                 'TEXCOORD_1': w.acc(A['UV2'].astype(np.float32), 5126, 'VEC2', 34962),
                 'COLOR_0': w.acc(A['COLOR'].astype(np.float32), 5126, 'VEC4', 34962),
                 'JOINTS_0': w.acc(np.zeros((n, 4), np.uint16), 5123, 'VEC4', 34962),
                 'WEIGHTS_0': w.acc(np.tile(np.array([1, 0, 0, 0], np.float32), (n, 1)), 5126, 'VEC4', 34962)}
        tg = []
        names = []
        for name, d in morphs.items():
            tg.append({'POSITION': w.sparse_vec3(d)})
            names.append(name)
        prim = {'attributes': attrs, 'indices': w.acc(A['T'].reshape(-1).astype(np.uint32), 5125, 'SCALAR', 34963),
                'mode': 4}
        if tg:
            prim['targets'] = tg
        node = f'hair_hd_{key}'
        w.g['meshes'].append({'name': node, 'primitives': [prim], 'weights': [0.0] * len(names),
                              'extras': {'targetNames': names}})
        w.g['nodes'].append({'name': node, 'mesh': len(w.g['meshes']) - 1, 'skin': 0})
        w.g['scenes'][0]['nodes'].append(len(w.g['nodes']) - 1)
        styles.append({'key': key, 'label': label, 'node': node, 'slide': slide,
                       'locks': [[m['cols'], int(m['tied']), int(m['short']), round(float(m.get('mass', 1.0)), 2)] for m in locks]})
        print(f'{race} {key:9s} {n:6d} verts {len(A["T"]):6d} tris  locks {len(locks)}  morphs {len(names)}')
    w.save(race_dir / 'hd_hair.gltf')
    out = {'v': 1, 'atlas': 'hd_hair/hd_hair_atlas.png', 'styles': styles, 'colours': tints(race_dir, meta, atlas)}
    (race_dir / 'hd_hair.json').write_text(json.dumps(out, indent=1), encoding='utf-8')


def main():
    races_dir = Path(sys.argv[1])
    races = [a for a in sys.argv[2:] if not a.startswith('--')]
    shared = races_dir.parent / 'hd_hair'
    shared.mkdir(exist_ok=True)
    tex = sorted((HERE / 'hand' / 'tex').glob('*.png'))
    atlas = hairtex.hand_atlas([str(t) for t in tex]) if tex else hairtex.clumps_atlas()
    hairtex.save(atlas, shared / 'hd_hair_atlas.png')
    carry = carry_names()
    ref = head_of(races_dir / 'cel_f')[0]
    for r in races:
        write_race(races_dir / r, None if r == 'cel_f' else ref, carry, atlas)


if __name__ == '__main__':
    main()
