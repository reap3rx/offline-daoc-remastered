"""The remastered night sky's star map (owner 2026-11-29: "our real sky emphasized would be best since these realms are
based on our real world. Make the milky way pop though and it'll feel more fantasy").

Bakes an equirectangular map of the celestial sphere - u = right ascension / 360 (east to the left as seen from
inside, so the shader reads it as it is), v = (90 - declination) / 180:
  - every star to magnitude 7.5 from the Hipparcos catalogue (d3-celestial's stars.8.json, BSD-3 - Olaf Frohn),
    each a soft dot sized and brightened by its magnitude and coloured by its B-V colour index, the brightest with a
    small glow; a star's alpha marks it for the shader's twinkle
  - the Milky Way from d3-celestial's mw.json (its five brightness outlines), blurred, broken by clumpy star clouds
    and dark dust lanes, warmer toward the galactic centre - made brighter and more vivid than the real one
    python build_starfield.py <stars.8.json> <mw.json> <out.png> [width]
"""
import json, math, sys
import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import gaussian_filter, map_coordinates

W = int(sys.argv[4]) if len(sys.argv) > 4 else 4096
H = W // 2
stars = json.load(open(sys.argv[1]))['features']
mw = json.load(open(sys.argv[2]))['features']


def uv(lon, dec):
    """Pixel of (ra degrees, dec degrees)."""
    return ((lon % 360.0) / 360.0 * W, (90.0 - dec) / 180.0 * H)


def bv_rgb(bv):
    """B-V colour index to a linear RGB tint (Ballesteros' temperature, then a blackbody fit), saturation lifted."""
    bv = min(max(bv, -0.4), 2.0)
    t = 4600.0 * (1.0 / (0.92 * bv + 1.7) + 1.0 / (0.92 * bv + 0.62))
    t /= 100.0
    r = 1.0 if t <= 66 else min(max(1.292936 * (t - 60) ** -0.1332047592, 0), 1)
    g = min(max(0.390081579 * math.log(t) - 0.631841444, 0), 1) if t <= 66 else min(max(1.129890861 * (t - 60) ** -0.0755148492, 0), 1)
    b = 1.0 if t >= 66 else (0.0 if t <= 19 else min(max(0.543206789 * math.log(t - 10) - 1.19625408, 0), 1))
    c = np.array([r, g, b]) ** 2.2
    c = c / max(c.max(), 1e-6)
    grey = c.mean()
    return np.clip(grey + (c - grey) * 1.35, 0, 1) / max(np.clip(grey + (c - grey) * 1.35, 0, 1).max(), 1e-6)


# ---------------------------------------------------------------- the Milky Way
levels = np.zeros((H, W), np.float32)
for f in mw:
    # each level: its rings combined even-odd (outer edges and holes alike). The band runs all the way round the sky,
    # so its edges are rings that circle the pole - unwrapped across ra 0/360 they don't close; such a ring is closed
    # through the top edge of the map, and two of them (the band's north and south edges) then leave the band between.
    lvl_mask = np.zeros((H, W), bool)
    for poly in f['geometry']['coordinates']:
        for ring in poly:
            pts = []
            prev = None
            for lon, dec in ring:
                x, y = uv(lon, dec)
                if prev is not None:
                    while x - prev > W / 2: x -= W
                    while prev - x > W / 2: x += W
                pts.append((x, y))
                prev = x
            span = pts[-1][0] - pts[0][0]
            if abs(span) > W / 2:                              # circles the pole
                pts = pts + [(pts[-1][0], -2.0), (pts[0][0], -2.0)]
            x_min = min(p[0] for p in pts)
            off = -math.floor(x_min / W) * W + W               # into the middle third of a 4W canvas
            canvas = Image.new('L', (W * 4, H), 0)
            d = ImageDraw.Draw(canvas)
            for shift in (-W, 0, W):
                d.polygon([(x + off + shift, y) for x, y in pts], fill=255)
            m = np.asarray(canvas) > 127
            fold = m[:, :W] | m[:, W:2 * W] | m[:, 2 * W:3 * W] | m[:, 3 * W:]
            lvl_mask ^= fold
    # (a level with an odd number of pole-circling rings leaves a cap over the pole: the band never reaches past
    # declination +-65, so whatever touches the map's top or bottom edge is dropped)
    from scipy.ndimage import label
    lab, n_lab = label(lvl_mask)
    for edge in (lab[0], lab[-1]):
        for v in np.unique(edge):
            if v:
                lvl_mask[lab == v] = False
    levels += lvl_mask.astype(np.float32)
glow = (0.55 * gaussian_filter(levels, sigma=(H / 45, W / 90), mode=('nearest', 'wrap')) +
        0.45 * gaussian_filter(levels, sigma=(H / 200, W / 400), mode=('nearest', 'wrap')))   # (soft edges, inner structure kept)
glow /= max(glow.max(), 1e-6)

rng = np.random.default_rng(29)


def noise(scale, octaves=5):
    out = np.zeros((H, W), np.float32)
    a = 1.0
    tot = 0.0
    for o in range(octaves):
        h0, w0 = max(2, int(H / scale)), max(4, int(W / scale))
        n = rng.random((h0, w0), dtype=np.float32)
        # (seamless across right ascension 0h - the map's left and right edges meet in the sky: a few columns wrapped
        # on each side before the resize, cut off after)
        pad = 3
        n = np.concatenate([n[:, -pad:], n, n[:, :pad]], axis=1)
        wide = int(round(W * (w0 + 2 * pad) / w0))
        n = np.asarray(Image.fromarray(n).resize((wide, H), Image.BICUBIC), np.float32)
        x0 = int(round(W * pad / w0))
        n = n[:, x0:x0 + W]
        out += a * n
        tot += a
        a *= 0.55
        scale /= 2.1
    return out / tot


clumps = noise(H / 6)
lanes = noise(H / 9, 4)
# star clouds: the glow broken into clumps; dust lanes: dark ribbons through the brighter levels
mw_lum = glow ** 1.15 * (0.45 + 1.1 * np.clip((clumps - 0.35) * 1.8, 0, 1.4))
lane = np.clip((np.abs(lanes - 0.5) * 2.0), 0, 1)
lane = gaussian_filter(lane, sigma=(H / 700, W / 1400), mode='wrap')
lane = 1.0 - 0.6 * np.clip(1.0 - lane * 2.4, 0, 1) * np.clip(glow * 1.8 - 0.3, 0, 1)
mw_lum *= lane
# colour: warm toward the galactic centre (ra 266.4, dec -28.9), cool blue-white elsewhere, a hint of pink nebulae
ys, xs = np.mgrid[0:H, 0:W]
ra = np.radians(xs / W * 360.0)
de = np.radians(90.0 - ys / H * 180.0)
gc_ra, gc_de = math.radians(266.4), math.radians(-28.9)
cosang = np.sin(de) * math.sin(gc_de) + np.cos(de) * math.cos(gc_de) * np.cos(ra - gc_ra)
warm = np.clip((cosang - 0.2) / 0.8, 0, 1) ** 1.5
col = np.stack([
    0.78 + 0.30 * warm,
    0.82 + 0.12 * warm,
    1.00 - 0.30 * warm,
], -1)
# galactic coordinates of every pixel (J2000 pole ra 192.859, dec 27.128; l of the north celestial pole 122.932)
pr, pd, l0 = math.radians(192.85948), math.radians(27.12825), math.radians(122.93192)
sinb = np.sin(de) * math.sin(pd) + np.cos(de) * math.cos(pd) * np.cos(ra - pr)
gb = np.degrees(np.arcsin(np.clip(sinb, -1, 1)))
gl = np.degrees(l0 - np.arctan2(np.cos(de) * np.sin(ra - pr),
                                np.sin(de) * math.cos(pd) - np.cos(de) * math.sin(pd) * np.cos(ra - pr)))
gl = (gl + 180.0) % 360.0 - 180.0                      # -180 .. 180, 0 = the centre
# the Great Rift: a dark lane along the plane from Cygnus (l ~ 80) to the centre and a little past, ragged edged
wob = (noise(H / 30, 3) - 0.5) * 3.0
rift_w = 1.6 + 1.4 * noise(H / 25, 3)
rift = np.exp(-0.5 * ((gb - 0.6 - wob) / rift_w) ** 2) * np.clip((80.0 - gl) / 15.0, 0, 1) * np.clip((gl + 25.0) / 10.0, 0, 1)
mw_lum *= 1.0 - 0.72 * rift * np.clip(noise(H / 40, 3) * 1.6, 0, 1)
# finer star clouds, and the grain of countless faint stars, thickest where the band is brightest
fine = noise(H / 22, 4)
mw_lum *= 0.65 + 0.7 * fine
gi = rng.random((H, W), dtype=np.float32)
grain = (gi > 1.0 - 0.22 * np.clip(glow * 1.4, 0, 1)) * rng.random((H, W), dtype=np.float32) * 0.5
grain = gaussian_filter(grain, 0.6)
mw_lum = mw_lum * 0.8 + grain * glow * 0.9
pink = np.clip((noise(H / 14) - 0.62) * 4.0, 0, 1) * glow
col[..., 0] += 0.25 * pink
col[..., 2] += 0.08 * pink
img = col * mw_lum[..., None] * 0.55

# ---------------------------------------------------------------- the stars
alpha = np.zeros((H, W), np.float32)
n = 0
for f in stars:
    mag = float(f['properties']['mag'])
    if mag > 7.5:
        continue
    lon, dec = f['geometry']['coordinates']
    try:
        bv = float(f['properties'].get('bv') or 0.6)
    except ValueError:
        bv = 0.6
    x, y = uv(lon, dec)
    flux = 10 ** (-0.4 * (mag - 1.0))                  # magnitude 1 = 1.0
    c = bv_rgb(bv)
    sig = 0.55 + 0.5 * max(0.0, 3.5 - mag) / 5.0       # brighter stars a touch bigger
    sx = sig / max(math.cos(math.radians(dec)), 0.08)  # (equirect: wider near the poles)
    r = int(math.ceil(sig * 3 + (6 if mag < 1.5 else 0)))
    rx = int(math.ceil(sx * 3 + (6 if mag < 1.5 else 0) / max(math.cos(math.radians(dec)), 0.08)))
    x0, y0 = int(x), int(y)
    yy, xx = np.mgrid[y0 - r:y0 + r + 1, x0 - rx:x0 + rx + 1]
    dx = (xx + 0.5 - x) / sx
    dy = (yy + 0.5 - y) / sig
    d2 = dx * dx + dy * dy
    core = np.exp(-0.5 * d2)
    halo = np.exp(-0.5 * d2 / 9.0) * 0.06 * min(flux, 8.0) if mag < 2.5 else 0.0
    peak = min(flux ** 0.62 * 1.4, 6.0)               # (compressed: faint stars still show, bright ones not blinding)
    v = core * peak + halo
    yy = np.clip(yy, 0, H - 1)
    xx = xx % W
    np.add.at(img, (yy, xx), v[..., None] * c)
    np.add.at(alpha, (yy, xx), core * min(1.0, peak))
    n += 1

out = np.clip(img / 2.2, 0, 1) ** (1 / 2.2)            # stored gamma-encoded (sRGB source_color in the shader)
a = np.clip(alpha, 0, 1)
rgba = np.dstack([out, a]).astype(np.float32)
Image.fromarray((rgba * 255 + 0.5).astype(np.uint8), 'RGBA').save(sys.argv[3])
print('%d stars, %dx%d -> %s' % (n, W, H, sys.argv[3]))
