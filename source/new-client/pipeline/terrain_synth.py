"""Ground blend for the housing zones that ship no ground of their own (MMOEngine).

Most player-housing zones (regions 2 / 102 / 202) carry only dat/csv/sounds: their sector.dat says use_texture=<entrance
zone> (13 / 114 / 213), but the entrance zone's painted ground and blend weights follow the entrance zone's own hills,
lakes and river, so they cannot be laid over another zone. This builds a blend for the zone in the same form
terrain_splat.decode() returns - per 204.8 m patch, the realm's ground textures in the entrance zone's order with a
128 x 128 weight map each - from the zone's own heights and water:

    dirt      - lake and river beds, a light scatter, and the steeper banks
    grass     - the fine speckle of the second grass over the base
    clusters  - patches of leaf litter / undergrowth / flowers
    shore     - a sandy band at the water's edge
    rock      - steep slopes (the zone-edge walls and plateau cliffs)
    path      - a thin worn line round the rim of the flat house plateaus, as the entrance zones have

Usage (the zone's built folder already has heights.f32, water.png and zone.json):
    python terrain_synth.py <built zone dir> <zone id> [--src <entrance zone id>]
"""
import json, sys
from pathlib import Path
import numpy as np

N = 1024                                  # weight texels across the zone (8 patches x 128), 1.6 m each
CELL = 1638.4 / N

# per realm (by entrance zone): base texture, then (texture, role, amount) in drawing order. tiles come from the
# entrance zone's textures.csv (TILES below, same values)
RECIPES = {
    13: ('darkgrass2', [('browndirt', 'dirt', 0.30), ('h_grass2', 'grass', 0.55), ('h_leafy_mixed', 'clusterA', 0.5),
                        ('greenundergrowth', 'clusterB', 0.45), ('shoresand', 'shore', 1.0),
                        ('bouldersnrocks', 'rock', 1.0), ('cobblestonepath', 'path', 0.9)]),
    114: ('darkgrass2', [('dirt1', 'dirt', 0.45), ('h_grass_craggy', 'grass', 0.45), ('rubblesand2', 'shore', 1.0),
                         ('evergreen', 'clusterA', 0.55), ('h_cliff_rock', 'rock', 1.0),
                         ('h_dirtycobbles02', 'path', 0.9)]),
    213: ('h_grass2', [('h_soil', 'dirt', 0.38), ('h_leafy_pinkflowers', 'clusterA', 0.5),
                       ('h_ground_scrub', 'clusterB', 0.45), ('h_leafy_mixed', 'clusterC', 0.45),
                       ('rock2', 'rock', 1.0), ('h_pavedslate', 'path', 0.9)]),
}
TILES = {'bouldersnrocks': 64.0, 'h_cliff_rock': 128.0, 'rock2': 64.0}
ENTRANCE = {2: 13, 102: 114, 202: 213}


def _resize(a, n):
    """Bicubic-ish resize of a square float grid to n x n (separable, numpy only)."""
    m = a.shape[0]
    x = (np.arange(n) + 0.5) * m / n - 0.5
    x = np.clip(x, 0, m - 1)
    i0 = np.floor(x).astype(int)
    i1 = np.minimum(i0 + 1, m - 1)
    t = x - i0
    t = t * t * (3 - 2 * t)                                  # smooth interpolation
    rows = a[i0] * (1 - t)[:, None] + a[i1] * t[:, None]
    return rows[:, i0] * (1 - t)[None, :] + rows[:, i1] * t[None, :]


def _noise(rng, cells):
    return _resize(rng.random((cells + 1, cells + 1)).astype(np.float32), N)


def _fbm(rng, cells, octaves=3):
    v, amp, tot = 0, 1.0, 0
    for o in range(octaves):
        v = v + _noise(rng, cells * 2 ** o) * amp
        tot += amp
        amp *= 0.5
    return v / tot


def _smooth(lo, hi, x):
    t = np.clip((x - lo) / (hi - lo), 0, 1)
    return t * t * (3 - 2 * t)


def _blur(a, r):
    """Box blur, radius r texels, applied twice (close to gaussian)."""
    for _ in range(2):
        p = np.pad(a, r, mode='edge')
        c = np.cumsum(np.cumsum(p, 0), 1)
        c = np.pad(c, ((1, 0), (1, 0)))
        k = 2 * r + 1
        a = (c[k:, k:] - c[:-k, k:] - c[k:, :-k] + c[:-k, :-k]) / (k * k)
    return a


def _dist(mask, steps=8):
    """Approximate distance (texels) from the True cells, up to `steps` texels."""
    d = np.full(mask.shape, float(steps + 1), np.float32)
    cur = mask.copy()
    d[cur] = 0
    for s in range(1, steps + 1):
        g = cur.copy()
        g[1:] |= cur[:-1]; g[:-1] |= cur[1:]; g[:, 1:] |= cur[:, :-1]; g[:, :-1] |= cur[:, 1:]
        d[g & ~cur] = s
        cur = g
    return d


def speckle(rng, density, grain=2):
    """The entrance zones' grainy weight look: fine noise cut at a level, softened, `density` of it covered."""
    n = _noise(rng, N // grain) * 0.7 + _noise(rng, N // (grain * 4)) * 0.3
    cut = np.quantile(n, 1 - density)
    return _smooth(cut - 0.04, cut + 0.04, n)


def synth(zone_id, heights, water_ids, water_levels, src):
    """{(px, py): [{'tex', 'tiles', 'tileable', 'weight'}]} like terrain_splat.decode(), plus the full-zone weights."""
    rng = np.random.default_rng(zone_id * 7919 + 17)
    base, recipe = RECIPES[src]
    h = _resize(heights.astype(np.float32), N)
    gy, gx = np.gradient(heights.astype(np.float32), 1638.4 / (heights.shape[0] - 1))
    slope = _resize(np.hypot(gx, gy), N)

    ids = water_ids[np.minimum((np.arange(N) * water_ids.shape[0]) // N, water_ids.shape[0] - 1)][:, np.minimum((np.arange(N) * water_ids.shape[1]) // N, water_ids.shape[1] - 1)]
    level = np.full((N, N), -1e9, np.float32)
    for wid, lv in water_levels.items():
        level[ids == wid] = lv
    depth = level - h
    wet = depth > 0
    near = _dist(wet, 6) * CELL                              # metres from the water's edge (dry side)

    coarse = _fbm(rng, 10)
    flat = _blur((slope < 0.06).astype(np.float32), 3)
    rim = np.clip(1 - np.abs(flat - 0.5) / 0.12, 0, 1) * (flat.max() > 0)
    rim *= _smooth(0.35, 0.45, _blur((slope < 0.06).astype(np.float32), 24))   # only round real plateaus
    rim *= _smooth(0.25, 0.35, _noise(rng, 40))              # the worn line breaks here and there

    roles = {
        'dirt': lambda a: np.maximum.reduce([_smooth(0.0, 0.6, depth),
                                             speckle(rng, a) * _smooth(0.35, 0.7, coarse),
                                             _smooth(0.18, 0.4, slope) * speckle(rng, 0.6)]),
        'grass': lambda a: speckle(rng, a) * (1 - _smooth(-0.3, 0.2, depth)),
        'clusterA': lambda a: _smooth(0.55, 0.7, _fbm(rng, 24)) * speckle(rng, a) * (1 - wet) * (slope < 0.4),
        'clusterB': lambda a: _smooth(0.58, 0.72, _fbm(rng, 18)) * speckle(rng, a) * (1 - wet) * (slope < 0.4),
        'clusterC': lambda a: _smooth(0.6, 0.72, _fbm(rng, 30)) * speckle(rng, a) * (1 - wet),
        'shore': lambda a: np.maximum(_smooth(6.0, 2.0, near) * (~wet), _smooth(1.2, 0.2, depth) * wet)
                           * speckle(rng, 0.85, 1) * a,
        'rock': lambda a: _smooth(0.55, 1.1, slope) * speckle(rng, 0.6) * a,
        'path': lambda a: rim * (~wet) * a,
    }
    full = [(base, np.zeros((N, N), np.float32))]
    for tex, role, amount in recipe:
        full.append((tex, np.clip(roles[role](amount), 0, 1).astype(np.float32)))

    out = {}
    for py in range(8):
        for px in range(8):
            sl = (slice(py * 128, (py + 1) * 128), slice(px * 128, (px + 1) * 128))
            out[(px, py)] = [{'tex': t, 'tiles': TILES.get(t, 256.0), 'tileable': True, 'weight': w[sl]}
                             for t, w in full]
    return out, full


def composite(full, colors):
    """The blend's low-frequency colour (base, then each layer over it by weight): the painted ground for distance."""
    c = np.ones((N, N, 3), np.float32) * colors[full[0][0]]
    for tex, w in full[1:]:
        c = c * (1 - w[..., None]) + colors[tex] * w[..., None]
    return c


def build(zdir, zone_id, src, texdir):
    """Writes splat/*.png, terrain/original/lod.png and the zone.json ground_splat / terrain_sets entries."""
    from PIL import Image
    zdir = Path(zdir)
    info = json.loads((zdir / 'zone.json').read_text(encoding='utf-8'))
    n = info['heights_size']
    heights = np.fromfile(zdir / 'heights.f32', '<f4').reshape(n, n)
    ids = np.asarray(Image.open(zdir / 'water.png'))
    levels = {w['id']: w['height'] for w in info.get('water', [])}
    patches, full = synth(zone_id, heights, ids, levels, src)
    sdir = zdir / 'splat'
    sdir.mkdir(exist_ok=True)
    splat = {'patches': {}, 'synthesized_from': src}
    for (px, py), layers in sorted(patches.items()):
        over = layers[1:9]
        files = []
        for k in range(0, 8, 4):
            chans = [over[i]['weight'] if i < len(over) else np.zeros((128, 128), np.float32) for i in range(k, k + 4)]
            img = Image.fromarray((np.clip(np.stack(chans, axis=2), 0, 1) * 255).astype(np.uint8), 'RGBA')
            name = f'patch_{px:02d}_{py:02d}_w{k // 4}.png'
            img.save(sdir / name)
            files.append(f'splat/{name}')
        splat['patches'][f'{px}_{py}'] = {'layers': [{'tex': l['tex'], 'tiles': l['tiles'], 'tileable': l['tileable']}
                                                     for l in layers[:9]], 'weights': files}
    colors = {}
    for tex, _ in full:
        img = Image.open(Path(texdir) / f'{tex}.png').convert('RGB')
        colors[tex] = np.asarray(img.resize((1, 1), Image.BOX), np.float32)[0, 0] / 255.0
    lod = composite(full, colors)
    gdir = zdir / 'terrain' / 'original'
    gdir.mkdir(parents=True, exist_ok=True)
    Image.fromarray((np.clip(lod, 0, 1) * 255).astype(np.uint8)).resize((2048, 2048), Image.BICUBIC).save(gdir / 'lod.png')
    info['ground_splat'] = splat
    info['terrain_sets'] = {'lod': 'terrain/original/lod.png'}
    return info, full


if __name__ == '__main__':
    import argparse
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('zdir')
    ap.add_argument('zone', type=int)
    ap.add_argument('--src', type=int, required=True)
    ap.add_argument('--tex', required=True, help='folder holding the ground textures as <name>.png')
    a = ap.parse_args()
    info, _ = build(a.zdir, a.zone, a.src, a.tex)
    (Path(a.zdir) / 'zone.json').write_text(json.dumps(info, indent=1), encoding='utf-8')
