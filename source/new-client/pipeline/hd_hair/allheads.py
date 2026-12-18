"""Claude 2026-12-17 (owner: "put the HD head for all of the other races and sexes (except Firbolg for now ...) in my
.blend working file, and make a basehair for each one ... the same hairline we've already made"): every race's HD head
(its head, eyes, lashes, mouth and body) to a .glb for Blender, and the owner's Basehair 1 (on the Celt female) moved
to each head - each control point to the same place on the head's texture, the same height over the scalp (HeadMap).
  python allheads.py <races dir> <base1.json> <out dir>
Writes <out>/<race>.glb, <out>/base_<race>.json and <out>/layout.json (each race's place in the scene)."""
import sys, json, pathlib
import numpy as np
from build_hd_hair import Gltf, Writer
from headmap import HeadMap, _samples
from scipy.spatial import cKDTree

K = 0.0254
RACES = ['cel_m', 'ava_f', 'ava_m', 'bri_f', 'bri_m', 'dwa_f', 'dwa_m', 'elf_m', 'fro_f', 'fro_m', 'hig_f', 'hig_m',
         'inc_f', 'inc_m', 'lur_f', 'lur_m', 'nor_f', 'nor_m', 'sar_f', 'sar_m', 'sha_f', 'sha_m']
SPACING = 0.6                                    # m between the mannequins (cel_f at 0, elf_f at 0.6 already)


def conv(P):
    return np.c_[P[:, 0], P[:, 2], -P[:, 1]] * K  # (glTF: Y up, metres - Blender turns it back to Z up)


class GLB(Writer):
    def material(self, name, color):
        self.g.setdefault('materials', []).append({'name': name, 'doubleSided': True, 'pbrMetallicRoughness': {
            'baseColorFactor': list(color), 'metallicFactor': 0.0, 'roughnessFactor': 0.7}})
        return len(self.g['materials']) - 1

    def mesh(self, name, P, T, mat):
        attrs = {'POSITION': self.acc(conv(P).astype(np.float32), 5126, 'VEC3', 34962, True)}
        prim = {'attributes': attrs, 'indices': self.acc(np.asarray(T).reshape(-1).astype(np.uint32), 5125, 'SCALAR', 34963),
                'mode': 4, 'material': mat}
        self.g['meshes'].append({'name': name, 'primitives': [prim]})
        self.g['nodes'].append({'name': name, 'mesh': len(self.g['meshes']) - 1})
        self.g['scenes'][0]['nodes'].append(len(self.g['nodes']) - 1)

    def save_glb(self, path):
        g = dict(self.g); g.pop('skins', None)
        g['buffers'] = [{'byteLength': len(self.data)}]
        js = json.dumps(g).encode(); js += b' ' * (-len(js) % 4)
        bn = bytes(self.data) + b'\0' * (-len(self.data) % 4)
        out = b'glTF' + (2).to_bytes(4, 'little') + (12 + 8 + len(js) + 8 + len(bn)).to_bytes(4, 'little')
        out += len(js).to_bytes(4, 'little') + b'JSON' + js + len(bn).to_bytes(4, 'little') + b'BIN\0' + bn
        open(path, 'wb').write(out)


GEO = {'sha_f', 'sha_m'}                         # (the Shar heads' texture lies differently: by shape instead)


def cranium(z):
    """The upper half of the head: its middle and its half-size on each axis."""
    P = z['head__hd__P']
    U = P[P[:, 2] > np.median(P[:, 2])]
    lo, hi = U.min(0), U.max(0)
    return (lo + hi) / 2, (hi - lo) / 2


def crown_w(z):
    """The skull's size: its depth front to back over the upper head (the ears stick out sideways, not back - an
    Inconnu's or lurikeen's ears had counted as head)."""
    P = z['head__hd__P']
    U = P[P[:, 2] > np.percentile(P[:, 2], 70)]
    return np.ptp(U[:, 1])


class GeoMap:
    """By shape: the point's place in the first head's cranium box -> the same place in the second's, then onto the
    second head's surface at the same height over it as over the first."""
    def __init__(self, za, zb):
        self.A, _, self.AN = _samples(za)
        self.B, _, self.BN = _samples(zb)
        self.ka, self.kb = cKDTree(self.A), cKDTree(self.B)
        self.ca, self.sa = cranium(za)
        self.cb, self.sb = cranium(zb)

    def __call__(self, X):
        X = np.atleast_2d(X)
        _, ia = self.ka.query(X)
        d = np.sum((X - self.A[ia]) * self.AN[ia], 1)
        Y = (self.A[ia] - self.ca) / self.sa * self.sb + self.cb
        _, ib = self.kb.query(Y)
        return self.B[ib] + self.BN[ib] * d[:, None]


def parts(race_dir):
    g = Gltf(race_dir / 'figure.gltf')
    z = {}
    for p in ('head__hd', 'head__hd_eyes', 'head__hd_lash', 'head__hd_mouth', 'body'):
        d = g.geo(p)
        z[p + '__P'] = d['P']; z[p + '__T'] = d['T']
        if p == 'head__hd':
            z[p + '__UV'] = d['UV']
    return z


if len(sys.argv) > 4:                            # (a list of its own: a look at other heads)
    RACES = sys.argv[4].split(',')
races_dir = pathlib.Path(sys.argv[1])
base = json.load(open(sys.argv[2]))
out = pathlib.Path(sys.argv[3]); out.mkdir(parents=True, exist_ok=True)
zc = parts(races_dir / 'cel_f')
layout = {'cel_f': 0.0, 'elf_f': SPACING}
for i, race in enumerate(RACES):
    off = SPACING * (i + 2)
    layout[race] = off
    z = parts(races_dir / race)
    w = GLB()
    w.g['nodes'] = []; w.g['scenes'] = [{'nodes': []}]
    ms = w.material('skin_' + race, (0.85, 0.68, 0.58, 1))
    mb = w.material('body_' + race, (0.55, 0.47, 0.42, 1))
    w.mesh('HD_head_' + race, z['head__hd__P'], z['head__hd__T'], ms)
    for p in ('head__hd_eyes', 'head__hd_mouth', 'head__hd_lash'):
        w.mesh(p.replace('head__', 'HD_') + '_' + race, z[p + '__P'], z[p + '__T'], mb)
    w.mesh('body_' + race, z['body__P'], z['body__T'], mb)
    w.save_glb(out / f'{race}.glb')
    hm = GeoMap(zc, z) if race in GEO else HeadMap(zc, z)
    # the strands as wide as the head is to the Celt female's (a broad dwarf's or lurikeen's skull left gaps)
    rs = float(crown_w(z) / crown_w(zc))
    bs = []
    for b in base:
        X = np.array(b['world']) / K                       # (cel_f stands at 0)
        Y = hm(X) * K + np.array([off, 0.0, 0.0])
        bs.append({'name': b['name'], 'world': Y.tolist(), 'rscale': rs})
    json.dump(bs, open(out / f'base_{race}.json', 'w'))
    top = z['head__hd__P'][:, 2].max() * K
    print(race, 'offset', off, 'head top %.3f m' % top, 'width x%.2f' % rs, 'by shape' if race in GEO else '')
json.dump(layout, open(out / 'layout.json', 'w'), indent=1)
print('done', len(RACES))
