"""An HD style rebuilt from an old one's shape (trace.py): the old style's strand flow traced into evenly spaced
paths, each a clump laid on the old surface. Its physics is read off the shape:
  - held: a path that never leaves the head for long (combed back, pulled into a bun, tucked behind the ear)
  - gathered (tied): paths that leave the head together at one small spot (a ponytail, a braid) - one heavy lock,
    its weight by how much hair is in it
  - short: a light piece rooted at the front (bangs, a lock by the face)
  - loose: the rest that hangs, in locks by where round the neck it hangs
The creator's Length and Volume are morphs worked out here, on the same mesh."""
import numpy as np
from scipy.spatial import cKDTree
import hairgen as hg
from hairgen import Hair, smoothstep
import trace as tr

LEAVE_IN = 0.45            # inches off the head: from here on the hair is free
MIN_HANG = 1.4             # inches hanging past that: less, and it stays held
GATHER_LINK = 0.9          # inches between leave points that gather together
GATHER_SPAN = 3.2          # a gathered group no wider than this (else it's a sheet: loose)
GATHER_MIN = 6
ROW_IN = 0.3


def _resample(L, n):
    sl = np.r_[0, np.cumsum(np.linalg.norm(L[1:] - L[:-1], axis=1))]
    t = np.linspace(0, sl[-1], n)
    return np.stack([np.interp(t, sl, L[:, c]) for c in range(3)], 1), t


def _along(C, s, sq):
    """Points of polyline C (arc lengths s) at arc lengths sq; past the end, carried on along the last tangent,
    falling a little."""
    out = np.stack([np.interp(sq, s, C[:, c]) for c in range(3)], 1)
    over = sq > s[-1]
    if over.any():
        t = C[-1] - C[-2]; t /= max(np.linalg.norm(t), 1e-9)
        u = (sq[over] - s[-1])[:, None]
        g = np.array([0, 0, -1.0])
        d = t * 0.75 + g * 0.25; d /= np.linalg.norm(d)
        out[over] = C[-1] + d * u
    return out


def build(head, P, T, UV, name='old', sep=0.45, test=0.15, width_k=2.3, under=True, front_short=True,
          held_zones=None, tie_hint=None, gathered=False, tie_top=False, clumps=False, clump_r=None, pin_front=False,
          side_braid=False):
    hg.RNG = np.random.default_rng(7)
    rng = np.random.default_rng(11)
    hr = Hair(head, name)
    hr.MORPH = {'hf_len': [], 'hf_len_s': [], 'hf_volume': [], 'hf_volume_s': []}
    hr.cap()
    for k in hr.MORPH:
        hr.MORPH[k].append(np.zeros_like(hr.P[-1]))
    surf = tr.Surface(P, T, UV)
    lines, norms = tr.streamlines(surf, sep=sep, test=test)
    hkd = head.kd
    recs = []
    for L, N in zip(lines, norms):
        dh, ih = hkd.query(L)
        dh = np.where(head.is_head[ih], dh, dh + 0.0)
        # the root: the end nearer the head (both far from it: the higher one) - but a piece lying on the face below the
        # hairline (a fringe over the brow) grows from its end inside the hairline
        flip = (dh[0] > 1.0 and dh[-1] > 1.0 and L[-1, 2] > L[0, 2]) or (min(dh[0], dh[-1]) <= 1.0 and dh[-1] < dh[0])
        if dh[0] < 1.0 and dh[-1] < 1.0:
            az_e, el_e = head.angles(np.array([L[0], L[-1]]))
            inside = el_e - head.hairline(az_e)
            front = np.array([L[0][1], L[-1][1]]) < head.c[1] - 1.0
            if front.all() and (inside[0] > 0) != (inside[1] > 0):
                flip = inside[1] > inside[0]
        if flip:
            L, N, dh = L[::-1], N[::-1], dh[::-1]
        out = np.sign(np.sum(N * (L - head.c), 1) + 1e-9)
        N = N * out[:, None]
        length = np.sum(np.linalg.norm(L[1:] - L[:-1], axis=1))
        m = int(np.clip(length / ROW_IN, 4, 60))
        C, s = _resample(L, m)
        Nn = np.stack([np.interp(s, np.r_[0, np.cumsum(np.linalg.norm(L[1:] - L[:-1], axis=1))], N[:, c]) for c in range(3)], 1)
        Nn /= np.maximum(np.linalg.norm(Nn, axis=1, keepdims=True), 1e-9)
        dC = np.interp(s, np.r_[0, np.cumsum(np.linalg.norm(L[1:] - L[:-1], axis=1))], dh)
        # free: well off the head, or below the hairline (past where hair grows: it hangs)
        az, el = head.angles(C)
        below = el < head.hairline(az) - 3.0
        off_i = np.where((dC > 1.1) | (below & (dC > 0.15)))[0]
        leave = s[off_i[0]] if len(off_i) else s[-1]
        recs.append(dict(C=C, N=Nn, s=s, leave=leave, len=s[-1], dist=dC))
    # kinds
    lp = np.array([np.interp(r['leave'], r['s'], r['C'][:, 0]) for r in recs]), \
        np.array([np.interp(r['leave'], r['s'], r['C'][:, 1]) for r in recs]), \
        np.array([np.interp(r['leave'], r['s'], r['C'][:, 2]) for r in recs])
    LP = np.stack(lp, 1)
    hang = np.array([r['len'] - r['leave'] for r in recs])
    kind = np.where(hang < MIN_HANG, 'held', 'loose').astype(object)
    # gathered (a ponytail's tie, a braid's start, a bun): where many lines converge off the scalp. The point with
    # the most different lines through a small ball, if enough: the tie. A line through it: held up to it, tied past.
    tie = None
    allp = np.concatenate([r['C'] for r in recs]); allo = np.concatenate([np.full(len(r['C']), i) for i, r in enumerate(recs)])
    alld = np.concatenate([r['dist'] for r in recs])
    kdp = cKDTree(allp)
    cand = np.where((alld > 0.15) & (alld < 1.5))[0][::3]
    best, bc = None, 0
    counts = []
    for ci in cand:
        nb = kdp.query_ball_point(allp[ci], 0.75)
        c = len(set(allo[nb]))
        counts.append(c)
        if c > bc:
            bc, best = c, allp[ci]
    if gathered and bc >= GATHER_MIN:
        tie = best
        if tie_top:                                  # (a braid: where it starts - the highest well-gathered point)
            cs = np.array(counts)
            good = cand[cs >= 0.6 * bc]
            tie = allp[good[np.argmax(allp[good, 2])]]
    gath = np.zeros(len(recs), bool)
    tie_s = np.zeros(len(recs))
    if tie is not None:
        for i, r in enumerate(recs):
            d = np.linalg.norm(r['C'] - tie, axis=1)
            j = int(np.argmin(d))
            if d[j] < 0.9 and r['len'] - r['s'][j] > 1.0:
                gath[i] = True
                tie_s[i] = r['s'][j]
        # lines that start inside the gathered hair (away from the head, near a gathered line past the tie)
        gp = [recs[i]['C'][recs[i]['s'] >= tie_s[i]] for i in np.where(gath)[0]]
        if gp:
            kdg = cKDTree(np.concatenate(gp))
            for i, r in enumerate(recs):
                if not gath[i] and r['dist'][0] > 0.8 and kdg.query(r['C'][0])[0] < 0.8:
                    gath[i] = True
                    tie_s[i] = 0.0
        # and any line whose free part lies mostly in the gathered hair's body
        gi = np.where(gath)[0]
        if len(gi):
            body = np.concatenate([recs[i]['C'][recs[i]['s'] >= tie_s[i]] for i in gi])
            kdb = cKDTree(body)
            for i, r in enumerate(recs):
                if gath[i]:
                    continue
                fp = r['C'][r['s'] >= r['leave']]
                if len(fp) >= 3 and np.mean(kdb.query(fp)[0] < 0.55) > 0.6:
                    gath[i] = True
                    tie_s[i] = r['leave']
        for i in np.where(gath)[0]:
            kind[i] = 'tied'
            recs[i]['leave'] = tie_s[i]
        # combed into the tie (it ends there): held all the way
        for i, r in enumerate(recs):
            if not gath[i] and np.linalg.norm(r['C'][-1] - tie) < 2.0:
                kind[i] = 'held'
    hr.tie = tie
    hang = np.array([r['len'] - r['leave'] for r in recs])
    # short: light pieces rooted at the front of the head (bangs, face locks)
    if front_short:
        for i, r in enumerate(recs):
            if kind[i] == 'loose' and r['C'][0, 1] < head.c[1] - 1.2 and hang[i] < 7.0:
                kind[i] = 'short'
    # pinned: the front hair (bangs pulled back, a fringe held in place) doesn't move
    if pin_front:
        for i, r in enumerate(recs):
            if kind[i] in ('loose', 'short') and r['C'][0, 1] < head.c[1] - 0.5:
                kind[i] = 'held'
    hr.side_braid = None
    if side_braid:
        hr.side_braid = _find_side_braid(P, T, recs, kind)
    # chains, ribbons
    tied_ids = [i for i in range(len(recs)) if kind[i] == 'tied']
    tie_chain = None
    tied_C = tied_s = None
    if tied_ids:
        # the gathered hair takes in the loose hair lying against it (a French braid's top, the hair round a tie)
        body = np.concatenate([recs[i]['C'][recs[i]['s'] >= recs[i]['leave']] for i in tied_ids])
        kdb = cKDTree(body)
        for i, r in enumerate(recs):
            if kind[i] in ('loose', 'short'):
                fp = r['C'][r['s'] >= r['leave']]
                if len(fp) >= 3 and np.mean(kdb.query(fp)[0] < 1.0) > 0.6:
                    kind[i] = 'tied'
                    tied_ids.append(i)
        if gathered == 'braid':
            # (a braid: all the hair hanging behind the neck, near the middle, is in it)
            for i, r in enumerate(recs):
                if kind[i] in ('loose', 'short'):
                    fp = r['C'][r['s'] >= r['leave']]
                    if len(fp) >= 2 and np.mean((fp[:, 1] > head.c[1] + 0.5) & (np.abs(fp[:, 0]) < 2.6)) > 0.6:
                        kind[i] = 'tied'
                        tied_ids.append(i)
        body = np.concatenate([recs[i]['C'][recs[i]['s'] >= recs[i]['leave']] for i in tied_ids])
        # its chain: the body's middle, top to bottom (its centroid in slices down it)
        zs = np.linspace(body[:, 2].max(), body[:, 2].min(), 16)
        mid = []
        for z0 in zs:
            sl = body[np.abs(body[:, 2] - z0) < max((zs[0] - zs[-1]) / 15, 0.3)]
            if len(sl):
                mid.append(sl.mean(0))
        mid = np.array(mid)
        mid, _ = _resample(mid, 14)
        tied_C = mid
        tied_s = np.r_[0, np.cumsum(np.linalg.norm(mid[1:] - mid[:-1], axis=1))]
        tie_chain = hr.new_chain(mid, 'tail', 0.0, width=GATHER_SPAN,
                                 mass=float(np.clip(len(tied_ids) / 5.0, 1.5, 3.5)))

    def on_tied(C):
        """Arc along the tied chain of each point (its nearest point on the chain); above its top: negative (held)."""
        d = np.linalg.norm(C[:, None] - tied_C[None], axis=2)
        j = np.argmin(d, 1)
        a = tied_s[j].astype(float)
        top = j == 0
        if top.any():
            t0 = tied_C[1] - tied_C[0]; t0 /= np.linalg.norm(t0)
            a[top] = (C[top] - tied_C[0]) @ t0
        return a
    if clumps:
        if hr.side_braid is not None:
            for i in hr.side_braid['lines']:
                kind[i] = 'gone'
        _clumps(hr, head, recs, kind, on_tied if tied_ids else None, tie_chain, sep, clump_r or {})
        if hr.side_braid is not None:
            _plait(hr, head, hr.side_braid['C'], hr.side_braid['r'])
        hr.kinds = kind
        return hr
    for layer in ((0, 1) if under else (0,)):
        for i, r in enumerate(recs):
            C, s, Nn = r['C'], r['s'], r['N']
            if layer == 1:
                C = C - Nn * 0.09
            w = width_k * sep * (0.85 + 0.3 * rng.random()) * (1.12 if layer else 1.0)
            if kind[i] == 'tied':
                cid = tie_chain
                arcs = on_tied(C)                   # (arc along the tied lock's own chain)
            elif kind[i] == 'held':
                cid = -1; arcs = None
            else:
                cid = hr.new_chain(_resample(C, 10)[0], kind[i], r['leave'], width=w) if layer == 0 else r['cid']
                r['cid'] = cid
                arcs = None
            col = int(rng.integers(4))
            prof = lambda q: (0.7 + 0.3 * smoothstep(0, 0.12, q)) * (1 - 0.8 * smoothstep(0.7, 1.0, q))
            n0 = hr.nv
            hr.ribbon(C, w, ridge=0.12, col=col, ao=(0.7 if layer else 0.85, 1.0), shade=0.82 if layer else 1.0,
                      outward=Nn, profile=prof, chain=cid, arcs=arcs)
            # the morphs: the same ribbon on moved centre lines
            hang_s = np.maximum(s - r['leave'], 0)
            free = hang_s > 0
            sl = np.where(free, r['leave'] + hang_s * 1.4, s)
            Cl = _along(C, s, sl)
            ss = np.where(free, r['leave'] + hang_s * 0.7, s)
            Cs_ = _along(C, s, ss)
            out = C - np.c_[np.full(len(C), head.c[0]), np.full(len(C), head.c[1]), np.minimum(C[:, 2], head.c[2])]
            out /= np.maximum(np.linalg.norm(out, axis=1, keepdims=True), 1e-9)
            vk = 0.45 * smoothstep(0, 2.5, s)[:, None] * (0.4 + 0.6 * smoothstep(0, 1.0, r['dist'])[:, None])
            Cv = C + out * vk
            Cf = head.collide(C - out * vk * 0.8, 0.12)
            k3 = 3
            for key, Cm in (('hf_len', Cl), ('hf_len_s', Cs_), ('hf_volume', Cv), ('hf_volume_s', Cf)):
                hr.MORPH[key].append(np.repeat(Cm - C, k3, 0))
            assert hr.nv - n0 == len(C) * k3
    hr.kinds = kind
    return hr


CLUMP_R = {'tied': 2.1, 'loose': 1.6, 'short': 1.4, 'held': 1.6}   # inches: lines this close (on average) are one clump


def _clumps(hr, head, recs, kind, on_tied, tie_chain, sep, rads):
    """The traced lines bundled into thick clumps (owner 2026-12-15: "big, thick clumped layers that layer on top of
    each other"): neighbouring lines of one kind are one clump - a solid, oval in section, along their middle, as wide
    as they spread, thick, tapering to the tip, its outer face on the old surface."""
    rng = np.random.default_rng(5)
    hr.clump_mode = True
    order = sorted(range(len(recs)), key=lambda i: -recs[i]['len'])
    used = np.array([kind[i] == 'gone' for i in range(len(recs))])
    groups = []
    tied = [i for i in range(len(recs)) if kind[i] == 'tied']
    if tied and getattr(hr, 'tie', None) is not None:
        # (the hair pulled back into the tie: smooth, flat clumps combed over the scalp to it - the traced lines there
        # bunch and cross; the front pieces - the bangs - stay as traced)
        for i in range(len(recs)):
            if kind[i] == 'held' and recs[i]['C'][0, 1] > head.c[1] - 1.8:
                used[i] = True
        _combed(hr, head, hr.tie, rng)
    if tied and on_tied is not None:
        _tied_clumps(hr, head, recs, tied, on_tied, tie_chain, rng)
        used[tied] = True
    for i in order:
        if used[i]:
            continue
        R = rads.get(kind[i], CLUMP_R[kind[i]])
        front_i = recs[i]['C'][0, 1] < head.c[1] - 1.8
        if front_i:
            R = 0.75                                 # (bangs: narrower locks, each to its own point)
        Ci, si = recs[i]['C'], recs[i]['s']
        grp = [i]; used[i] = True
        for j in order:
            if used[j] or kind[j] != kind[i]:
                continue
            Cj, sj = recs[j]['C'], recs[j]['s']
            L = 0.75 * min(si[-1], sj[-1])
            q = np.linspace(0, L, 8)
            pi = _along(Ci, si, q); pj = _along(Cj, sj, q)
            if np.mean(np.linalg.norm(pi - pj, axis=1)) < R:
                grp.append(j); used[j] = True
        groups.append(grp)
    hr.clump_groups = groups
    for gi, grp in enumerate(groups):
        seed = grp[0]
        L = recs[seed]['len']
        m = int(np.clip(L / 0.45, 6, 36))
        q = np.linspace(0, L, m)
        pts = np.stack([_along(recs[j]['C'], recs[j]['s'], np.minimum(q, recs[j]['len'])) for j in grp])
        nrm = np.stack([np.stack([np.interp(np.minimum(q, recs[j]['len']), recs[j]['s'], recs[j]['N'][:, c]) for c in range(3)], 1) for j in grp])
        live = np.stack([q <= recs[j]['len'] + 1e-6 for j in grp])          # (a shorter line: not past its end)
        # its middle: the longest line's own path (smooth), moved across to the middle of the lines with it
        C = pts[0].copy()
        n = nrm[0].copy()
        n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
        t = np.gradient(C, axis=0); t /= np.maximum(np.linalg.norm(t, axis=1, keepdims=True), 1e-9)
        n -= np.sum(n * t, 1, keepdims=True) * t; n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
        sd = np.cross(t, n)
        latv = np.sum((pts - C[None]) * sd[None], 2)
        latv = np.where(live, latv, np.nan)
        lo = np.nan_to_num(np.nanmin(latv, 0)); hi = np.nan_to_num(np.nanmax(latv, 0))
        sm = lambda a: np.convolve(np.pad(a, 3, mode='edge'), np.ones(7) / 7, 'valid')
        lo, hi = sm(lo), sm(hi)
        C = C + sd * (0.5 * (lo + hi))[:, None]
        k = kind[seed]
        held = k == 'held'
        front_c = recs[seed]['C'][0, 1] < head.c[1] - 1.8
        width = (hi - lo) + sep * (1.9 if front_c else (2.6 if held else 1.6))
        # (the ends staggered: each clump stops at its own length, so no straight cut line)
        cutk = rng.uniform(0.8, 1.0) if L > 1.5 else 1.0
        mk = max(int(len(q) * cutk), 6)
        q, C, n, t, sd, width = q[:mk], C[:mk], n[:mk], t[:mk], sd[:mk], width[:mk]
        L = q[-1]
        sq = q / L
        # to a point (owner 2026-12-15: "come to a point rather than flat, cut off ends" - as anime hair clumps do)
        prof = (0.75 + 0.25 * smoothstep(0, 0.12, sq)) * (1 - 0.97 * smoothstep(0.42, 1.0, sq) ** 0.8)
        if front_c:
            prof = (0.15 + 0.85 * smoothstep(0, 0.3, sq)) * (1 - 0.97 * smoothstep(0.45, 1.0, sq) ** 0.8)
        W = width * prof
        TH = (np.clip(0.22 * width, 0.16, 0.3) if front_c else np.clip(0.12 * width, 0.1, 0.22) if held else np.clip(0.32 * width, 0.22, 0.6)) * \
            (0.8 + 0.2 * smoothstep(0, 0.12, sq)) * (1 - 0.9 * smoothstep(0.5, 1.0, sq))
        C = C - n * TH[:, None] * 0.45                                               # (its outer face where the old surface was)
        if not held and L > 2.0:
            # and a little flare: the last of it turns off its line, each its own way
            fl = rng.normal(0, 1, 2); fl /= max(np.linalg.norm(fl), 1e-9)
            amp = rng.uniform(0.15, 0.5) * min(L / 6.0, 1.0)
            fd = fl[0] * sd + abs(fl[1]) * n
            C = C + fd * (amp * smoothstep(0.65, 1.0, sq) ** 2)[:, None]
            t = np.gradient(C, axis=0); t /= np.maximum(np.linalg.norm(t, axis=1, keepdims=True), 1e-9)
        # its arc along its lock
        if k == 'tied':
            cid, arcs = tie_chain, on_tied(C)
        elif k == 'held':
            cid, arcs = -1, None
        else:
            leave = float(np.median([recs[j]['leave'] for j in grp]))
            vol = float(np.sum(W * TH) * (q[1] - q[0]))
            cid = hr.new_chain(_resample(C, 10)[0], k, leave, width=float(np.median(W)), volume=vol)
            arcs = None
        _solid(hr, C, t, sd, n, W, TH, sq, cid, arcs, col=int(rng.integers(4)), shade=0.95 + 0.1 * rng.random(),
               head=head, rec=(recs[seed], q), sides=8)


def _solid(hr, C, t, sd, n, W, TH, sq, cid, arcs, col, shade, head, rec, sides=10):
    """One clump as a closed tube of `sides` round an oval section (wide across, thinner through), and its morphs."""
    m = len(C)
    ang = np.linspace(0, 2 * np.pi, sides + 1)
    ca, sa = np.cos(ang), np.sin(ang)
    # (a lens more than an ellipse: flatter faces, rounder edges)
    fa = np.sign(sa) * np.abs(sa) ** 0.7
    P = (C[:, None] + (0.5 * W)[:, None, None] * ca[None, :, None] * sd[:, None] +
         (0.5 * TH)[:, None, None] * fa[None, :, None] * n[:, None])
    N = ca[None, :, None] * sd[:, None] / np.maximum(0.5 * W, 1e-3)[:, None, None] + \
        sa[None, :, None] * n[:, None] / np.maximum(0.5 * TH, 1e-3)[:, None, None]
    N /= np.maximum(np.linalg.norm(N, axis=2, keepdims=True), 1e-9)
    k = sides + 1
    T = []
    for i in range(m - 1):
        for j in range(sides):
            a = i * k + j; b = a + 1; c = a + k; d = c + 1
            T += [(a, b, c), (b, d, c)]
    u = (col + 0.02 + 0.96 * ang / (2 * np.pi)) / hg.ATLAS
    UV = np.stack(np.meshgrid(u, sq), -1).reshape(-1, 2)
    # shade: the side facing the head darker, the root darker
    ao = (0.72 + 0.28 * (0.5 + 0.5 * sa))[None, :] * (0.8 + 0.2 * smoothstep(0, 0.3, sq))[:, None] * shade
    VC = np.repeat(ao.reshape(-1, 1), 3, 1)
    TG = np.repeat(t, k, 0)
    if arcs is None:
        arcs = np.r_[0, np.cumsum(np.linalg.norm(C[1:] - C[:-1], axis=1))]
    hr.add_mesh(P.reshape(-1, 3), np.array(T), UV, TG, VC, N.reshape(-1, 3), cid, np.repeat(arcs, k))
    # morphs, as the ribbons': the centre line moved, the section with it
    r, q = rec
    s = np.r_[0, np.cumsum(np.linalg.norm(C[1:] - C[:-1], axis=1))]
    leave = r['leave']
    hang = np.maximum(s - leave, 0); free = hang > 0
    Cl = _along(C, s, np.where(free, leave + hang * 1.4, s))
    Cs_ = _along(C, s, np.where(free, leave + hang * 0.7, s))
    out = C - np.c_[np.full(m, head.c[0]), np.full(m, head.c[1]), np.minimum(C[:, 2], head.c[2])]
    out /= np.maximum(np.linalg.norm(out, axis=1, keepdims=True), 1e-9)
    vk = 0.45 * smoothstep(0, 2.5, s)[:, None]
    Cv = C + out * vk
    Cf = head.collide(C - out * vk * 0.8, 0.12)
    for key, Cm in (('hf_len', Cl), ('hf_len_s', Cs_), ('hf_volume', Cv), ('hf_volume_s', Cf)):
        hr.MORPH[key].append(np.repeat(Cm - C, k, 0))


def _tied_clumps(hr, head, recs, tied, on_tied, tie_chain, rng, n_clumps=6):
    """A ponytail / braid as a few big clumps round its own middle line, filling the original's volume: at each step
    down the tied chain, how far the original hair reaches out from the middle, by direction round it."""
    C0 = hr.chains[tie_chain]['points']
    C0, _ = _resample(C0, 40)
    s0 = np.r_[0, np.cumsum(np.linalg.norm(C0[1:] - C0[:-1], axis=1))]
    t0 = np.gradient(C0, axis=0); t0 /= np.linalg.norm(t0, axis=1, keepdims=True)
    # frame down the chain (parallel transport)
    a0 = np.cross(t0[0], [0, 0, 1.0]); a0 /= max(np.linalg.norm(a0), 1e-9)
    fa = np.zeros_like(C0); fb = np.zeros_like(C0)
    ref = a0
    for i in range(len(C0)):
        ref = ref - (ref @ t0[i]) * t0[i]; ref /= max(np.linalg.norm(ref), 1e-9)
        fa[i] = ref; fb[i] = np.cross(t0[i], ref)
    pts = np.concatenate([recs[i]['C'][recs[i]['s'] >= recs[i]['leave']] for i in tied])
    # each original point: its place along the chain and its angle / distance round it
    d = np.linalg.norm(pts[:, None] - C0[None], axis=2)
    j = np.argmin(d, 1)
    rel = pts - C0[j]
    x = np.sum(rel * fa[j], 1); y = np.sum(rel * fb[j], 1)
    th = np.arctan2(y, x); rr = np.hypot(x, y)
    NB = 12
    env = np.zeros((len(C0), NB))
    for i in range(len(C0)):
        m = np.abs(j - i) <= 1
        for b in range(NB):
            mb = m & (((th + np.pi) / (2 * np.pi) * NB).astype(int) % NB == b)
            env[i, b] = np.percentile(rr[mb], 85) if mb.sum() >= 2 else np.nan
    # fill holes: along, then round
    for b in range(NB):
        col = env[:, b]; good = ~np.isnan(col)
        env[:, b] = np.interp(np.arange(len(col)), np.where(good)[0], col[good]) if good.sum() >= 2 else 0.6
    env = np.maximum(env, 0.25)
    env = (np.roll(env, 1, 1) + np.roll(env, -1, 1) + 2 * env) / 4
    L = s0[-1]
    for k in range(n_clumps):
        ang = 2 * np.pi * k / n_clumps + rng.normal(0, 0.12)
        b = int(((ang + np.pi) / (2 * np.pi) * NB)) % NB
        R = env[:, b]
        off = 0.55 * R
        twist = 0.35 * np.sin(s0 / max(L, 1e-6) * np.pi * 1.5 + k)          # (the clumps wind a little round it)
        aa = ang + twist
        dirv = np.cos(aa)[:, None] * fa + np.sin(aa)[:, None] * fb
        C = C0 + dirv * off[:, None]
        # its section: across (round the tail) as wide as its share of the round, through (outward) half the reach
        W = np.clip(2 * np.pi * off / n_clumps * 1.55, 0.35, None)
        TH = np.clip(0.75 * R, 0.25, None)
        sq = s0 / L
        prof = (0.85 + 0.15 * smoothstep(0, 0.1, sq)) * (1 - 0.96 * smoothstep(0.5, 1.0, sq) ** 0.8)
        fl = rng.normal(0, 1, 2)
        C = C + (fl[0] * fa + fl[1] * fb) * (0.35 * smoothstep(0.7, 1.0, sq) ** 2)[:, None]
        lk = rng.uniform(0.82, 1.0)                                          # (each clump its own length)
        m = max(int(len(C) * lk), 6)
        C, W, TH, sq2, dv = C[:m], (W * prof)[:m], (TH * prof)[:m], sq[:m] / sq[m - 1], dirv[:m]
        t = np.gradient(C, axis=0); t /= np.linalg.norm(t, axis=1, keepdims=True)
        n = dv - np.sum(dv * t, 1, keepdims=True) * t; n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
        sd = np.cross(t, n)
        arcs = on_tied(C)
        rec = dict(leave=0.0)
        _solid(hr, C, t, sd, n, W, TH, sq2, tie_chain, arcs, col=int(rng.integers(4)), shade=0.92 + 0.12 * rng.random(),
               head=head, rec=(rec, None), sides=10)


def _find_side_braid(P, T, recs, kind):
    """The style's small braid (a piece of its own on the old model, along the side of the head): its middle line
    and its reach, and the traced lines that lie in it."""
    key = np.round(P / 0.01).astype(np.int64)
    _, wid = np.unique(key, axis=0, return_inverse=True); wid = wid.reshape(-1)
    par = np.arange(wid.max() + 1)

    def f(a):
        while par[a] != a:
            par[a] = par[par[a]]; a = par[a]
        return a
    for t in T:
        a, b, c = f(wid[t[0]]), f(wid[t[1]]), f(wid[t[2]])
        par[b] = a; par[f(c)] = a
    comp = np.array([f(w) for w in wid])
    u, cnt = np.unique(comp, return_counts=True)
    if len(u) < 3:
        return None
    small = u[np.argsort(cnt)][0]                                # (the smallest piece)
    Q = P[comp == small]
    # its middle line: along its long axis, the centre of each slice
    c0 = Q.mean(0)
    w, v = np.linalg.eigh(np.cov((Q - c0).T))
    ax = v[:, -1]
    pr = (Q - c0) @ ax
    bins = np.linspace(pr.min(), pr.max(), 12)
    C, R = [], []
    for a, b in zip(bins[:-1], bins[1:]):
        m = (pr >= a) & (pr <= b)
        if m.sum() >= 3:
            cc = Q[m].mean(0); C.append(cc)
            R.append(np.percentile(np.linalg.norm(Q[m] - cc, axis=1), 70))
    C = np.array(C); R = np.array(R)
    kd = cKDTree(Q)
    lines = [i for i, r in enumerate(recs) if np.mean(kd.query(r['C'])[0] < 0.25) > 0.6]
    return dict(C=C, r=float(np.median(R)), lines=lines)


def _plait(hr, head, C0, r, crossings=7):
    """A small three-strand plait along a middle line, held (it's pinned along the head)."""
    C, s = _resample(C0, 60)
    C = head.collide(C, r * 0.9)
    t = np.gradient(C, axis=0); t /= np.linalg.norm(t, axis=1, keepdims=True)
    n = head.surf_normal(C)
    n -= np.sum(n * t, 1, keepdims=True) * t; n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
    sd = np.cross(t, n)
    sq = s / s[-1]
    ph = sq * crossings * np.pi
    for j in range(3):
        qph = ph + 2 * np.pi * j / 3
        lat = 0.55 * r * np.sin(qph)
        dep = 0.3 * r * np.sin(2 * qph)
        Sj = C + sd * lat[:, None] + n * dep[:, None]
        tj = np.gradient(Sj, axis=0); tj /= np.linalg.norm(tj, axis=1, keepdims=True)
        nj = n - np.sum(n * tj, 1, keepdims=True) * tj; nj /= np.maximum(np.linalg.norm(nj, axis=1, keepdims=True), 1e-9)
        sdj = np.cross(tj, nj)
        W = np.full(len(C), r * 0.95) * (1 - 0.5 * smoothstep(0.85, 1.0, sq))
        TH = np.full(len(C), r * 0.6) * (1 - 0.5 * smoothstep(0.85, 1.0, sq))
        _solid(hr, Sj, tj, sdj, nj, W, TH, sq, -1, None, col=j, shade=0.95, head=head, rec=(dict(leave=1e9), None), sides=8)


def _combed(hr, head, tie, rng, spacing=17.0):
    """Hair combed flat over the scalp from the hairline and the crown back to the tie: thin, wide clumps, two layers."""
    taz, tel = head.angles(tie)
    for layer, sp, off in ((0, spacing, 0.07), (1, spacing * 1.25, 0.2)):
        roots = np.r_[hg.poisson_roots(head, (-180, 180), (-70, 88), sp, rng=np.random.default_rng(30 + layer)),
                      np.c_[np.arange(-176, 180, sp * 0.8), head.hairline(np.arange(-176, 180, sp * 0.8)) + 1.5],
                      # (a lower front: the bangs grow from it, no skin between them and the hair combed back)
                      np.c_[np.arange(-50, 51, sp * 0.7), head.hairline(np.arange(-50, 51, sp * 0.7)) - 9]]
        # (not the front: the bangs are there; not round the tie itself)
        keep = [(a, e) for a, e in roots if True
                and np.degrees(np.arccos(np.clip(head.dirv(a, e) @ head.dirv(taz, tel), -1, 1))) > 10]
        for az, el in keep:
            a = head.dirv(az, el); b = head.dirv(taz, tel)
            om = np.arccos(np.clip(a @ b, -1, 1))
            ts = np.linspace(0, 1, 16)
            D = (np.sin((1 - ts) * om)[:, None] * a + np.sin(ts * om)[:, None] * b) / np.sin(om)
            ang = np.array([head.angles(head.c + d) for d in D])
            C = head.scalp(ang[:, 0], ang[:, 1], off + 0.1 * smoothstep(0.6, 1.0, ts))
            C, s = _resample(C, 14)
            t = np.gradient(C, axis=0); t /= np.linalg.norm(t, axis=1, keepdims=True)
            n = head.surf_normal(C)
            n -= np.sum(n * t, 1, keepdims=True) * t; n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
            sd = np.cross(t, n)
            sq = s / s[-1]
            W = 2.1 * (0.8 + 0.2 * smoothstep(0, 0.15, sq)) * (1 - 0.7 * smoothstep(0.5, 1.0, sq))
            TH = np.full(len(C), 0.13) * (1 - 0.5 * smoothstep(0.6, 1.0, sq))
            _solid(hr, C, t, sd, n, W, TH, sq, -1, None, col=int(rng.integers(4)), shade=0.92 + 0.08 * layer,
                   head=head, rec=(dict(leave=1e9), None), sides=6)
