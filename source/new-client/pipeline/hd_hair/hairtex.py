"""Procedural hair textures (neutral grey so the game's hair tints still apply).
strands(): an atlas of `cols` strand cards side by side, v = 0 root .. 1 tip, alpha cut-out with ragged tips.
cap(): the scalp cap texture, v 0..0.5 fades in from the hairline."""
import numpy as np
from PIL import Image


def _blur(a, r=1):
    for _ in range(r):
        a = (np.roll(a, 1, 1) + np.roll(a, -1, 1) + 2 * a) / 4
    return a


def strands(w=256, h=1024, cols=4, seed=11):
    rng = np.random.default_rng(seed)
    A = np.zeros((h, w * cols), np.float32)
    C = np.zeros((h, w * cols), np.float32)
    D = np.zeros((h, w * cols), np.float32)       # strand id brightness accumulation
    v = np.arange(h) / (h - 1)
    for c in range(cols):
        n = 260
        for s in range(n):
            x0 = rng.beta(1.6, 1.6)                      # fewer strands near the card edges
            edge = min(x0, 1 - x0) * 2                  # 0 at edge .. 1 centre
            vend = np.clip(0.98 - rng.gamma(1.4, 0.10) * (1.4 - edge), 0.35, 1.0)
            vstart = 0.0 if rng.random() < 0.85 else rng.uniform(0, 0.3)
            drift = rng.normal(0, 0.03) * v + 0.008 * np.sin(v * rng.uniform(3, 9) + rng.uniform(0, 6))
            xs = (x0 + drift) * (w - 1) + c * w
            bright = rng.uniform(0.55, 1.0)
            wid = rng.uniform(0.6, 1.5) * (1 - 0.55 * v)   # strands thin toward the tip
            m = (v >= vstart) & (v <= vend)
            tipfade = np.clip((vend - v) / 0.06, 0, 1)
            xi = np.floor(xs).astype(int)
            for dx in (-2, -1, 0, 1, 2):
                xx = np.clip(xi + dx, c * w, c * w + w - 1)
                cov = np.clip(wid + 0.5 - np.abs(xi + dx + 0.5 - xs), 0, 1) * tipfade * m
                A[np.arange(h), xx] = np.maximum(A[np.arange(h), xx], cov)
                C[np.arange(h), xx] += cov * bright
                D[np.arange(h), xx] += cov
    alb = np.where(D > 0, C / np.maximum(D, 1e-6), 0.75)
    # a fuller, darker base near the root so the card reads as a clump, not a comb
    base = np.clip(1.15 - v * 1.1, 0, 1)[:, None] * 0.85
    edgecol = np.zeros(w * cols, np.float32)
    for c in range(cols):
        x = np.arange(w) / (w - 1)
        edgecol[c * w:(c + 1) * w] = np.clip(1 - np.abs(x - 0.5) * 2.4, 0, 1)
    A = np.maximum(A, base * edgecol[None, :])
    A = _blur(A, 1)
    A *= np.clip(v / 0.035, 0, 1)[:, None] * 0.6 + 0.4       # a soft start, so clump roots blend in
    alb = 0.35 + 0.65 * alb
    alb = np.where(A > 0.02, alb, 0.6)
    img = np.dstack([alb, alb, alb, A])
    return img


def cap(w=256, h=256, seed=5):
    rng = np.random.default_rng(seed)
    v = np.arange(h) / (h - 1)                 # 0..1 ; the mesh uses 0..0.5 (hairline .. full)
    A = np.zeros((h, w), np.float32); L = np.full((h, w), 0.5, np.float32)
    dens = np.clip(v / 0.5, 0, 1)
    for x in range(w):
        thr = rng.random()
        start = rng.uniform(0, 0.5) * 1.0
        for y in range(h):
            pass
    xs = np.arange(w)
    thr = rng.random(w)
    vv = np.clip(v[:, None] / 0.5, 0, 1)
    A = (vv > thr[None, :] * 0.9).astype(np.float32)
    A = np.maximum(A, (v[:, None] > 0.42).astype(np.float32))
    L = 0.45 + 0.3 * rng.random(w)[None, :] * np.ones((h, 1))
    A = _blur(A, 1)
    return np.dstack([L, L, L, A]).astype(np.float32)


def save(img, path):
    Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8), 'RGBA').save(path)


if __name__ == '__main__':
    t = strands()
    save(t, '/tmp/claude-0/strands.png')
    Image.fromarray((np.clip(t[..., 3], 0, 1) * 255).astype(np.uint8)).resize((512, 512)).save('/tmp/claude-0/strands_a.png')


def leather(w=256, h=1024, seed=9):
    rng = np.random.default_rng(seed)
    base = np.array([0.30, 0.19, 0.11])
    n = rng.normal(0, 1, (h // 8, w // 8))
    n = np.kron(n, np.ones((8, 8)))[:h, :w]
    for _ in range(3):
        n = (np.roll(n, 1, 0) + np.roll(n, -1, 0) + np.roll(n, 1, 1) + np.roll(n, -1, 1) + 4 * n) / 8
    v = np.arange(h)[:, None] / h
    wrap = 0.85 + 0.15 * np.cos(v * np.pi * 2 * 6)                 # the band's wraps
    img = base[None, None, :] * (0.85 + 0.25 * n[..., None]) * wrap[..., None]
    return np.dstack([img, np.ones((h, w))]).astype(np.float32)


def atlas():
    """The shared HD hair atlas: 4 strand cards, the scalp cap, the band's leather (hairgen.ATLAS columns)."""
    s = strands(256, 1024, 4)
    c = cap(256, 256)
    c = np.repeat(c, 4, 0)                                         # (its v 0..0.5 -> the top half of the column)
    return np.concatenate([s, c, leather()], 1)


def clumps_atlas(seed=21):
    """The atlas for the solid clumps (owner 2026-12-15: "too much noise"): each strand column a quiet, even colour
    with a few soft, wide strand bands along it and a fine grain, solid down to the last part, where it breaks into a
    few ragged points. Columns 4/5 the scalp cap and the band as before."""
    rng = np.random.default_rng(seed)
    w, h = 256, 1024
    cols = []
    v = (np.arange(h) / (h - 1))[:, None]
    x = (np.arange(w) / w)[None, :]
    for c in range(4):
        alb = np.full((h, w), 0.66, np.float32)
        for k in range(rng.integers(5, 8)):                       # soft wide bands (the clump's sub-locks)
            f = rng.uniform(1, 4); ph = rng.uniform(0, 6.28); a = rng.uniform(0.03, 0.07)
            alb += a * np.sin(2 * np.pi * (x * f + ph + 0.15 * np.sin(v * rng.uniform(2, 5) + ph)))
        grain = rng.normal(0, 1, (1, w)).astype(np.float32)        # fine grain, streaked along the strand
        for _ in range(2):
            grain = (np.roll(grain, 1, 1) + np.roll(grain, -1, 1) + 2 * grain) / 4
        alb += 0.035 * grain * np.ones((h, 1))
        alb *= (0.88 + 0.12 * np.clip(v / 0.25, 0, 1))             # a little darker into the root
        # the tip: ragged points - each strand-group ends at its own length
        ends = 0.84 + 0.14 * rng.random((1, w))
        ends = np.repeat(ends[:, ::8], 8, 1)[:, :w]
        ends = 0.5 * ends + 0.5 * (0.84 + 0.14 * rng.random((1, w)))
        alpha = np.clip((ends - v) / 0.03, 0, 1).astype(np.float32)
        cols.append(np.dstack([alb, alb, alb, alpha]))
    s = np.concatenate(cols, 1)
    c = cap(256, 256)
    c = np.repeat(c, 4, 0)
    return np.concatenate([s, c, leather()], 1).astype(np.float32)


HAND_CONTRAST = 0.25


def hand_atlas(paths):
    """The owner's own strand textures (2026-12-16, painted grey: the game colours them) as strand columns 0-3 - as
    painted, the image's width round the strand, its height along it - and the scalp cap and the band as before."""
    cols = []
    for p in paths[:4]:
        im = Image.open(p).convert('LA').resize((256, 1024), Image.LANCZOS)
        a = np.asarray(im).astype(np.float32) / 255.0
        # (as painted: owner 2026-12-16 lightened them and took their contrast down himself - Claude's own 60% contrast
        # and lift, from earlier, no longer on top)
        # (owner 2026-12-16: "the hair models themselves have physical texture, I want to make the painted texture as
        # subtle as possible": a quarter of his painted contrast, round his own brightness - a whisper of strands)
        g = np.clip(a[..., 0].mean() + (a[..., 0] - a[..., 0].mean()) * HAND_CONTRAST, 0, 1)
        cols.append(np.dstack([g, g, g, a[..., 1]]))
    while len(cols) < 4:
        cols.append(cols[len(cols) % max(len(paths), 1)])
    s = np.concatenate(cols, 1)
    c = np.repeat(cap(256, 256), 4, 0)
    return np.concatenate([s, c, leather()], 1).astype(np.float32)
