"""Strand paths traced over an old hair style's own surface (owner 2026-12-15: "as close as possible to their original
shape, just fitted to work better with physics").

The old style (already fitted to the HD head) is sampled densely; at each sample the way its strands run is the
direction its texture's v grows (dP/dv). Evenly spaced streamlines (Jobard & Lefer) are traced along that field over
the surface, both ways from each seed, until they run off the mesh. Each one becomes a clump laid on the old surface,
so the silhouette, the waves, the bulk and the tucked parts are the original's - but every clump now has a root, a
length along it and a place where it leaves the head (its physics)."""
import numpy as np
from scipy.spatial import cKDTree


def field(P, T, UV, per_sq_in=40.0, seed=3):
    """Samples of the old surface: points, normals, strand directions (unit, sign arbitrary), triangle ids."""
    rng = np.random.default_rng(seed)
    a, b, c = P[T[:, 0]], P[T[:, 1]], P[T[:, 2]]
    ua, ub, uc = UV[T[:, 0]], UV[T[:, 1]], UV[T[:, 2]]
    e1, e2 = b - a, c - a
    d1, d2 = ub - ua, uc - ua
    det = d1[:, 0] * d2[:, 1] - d1[:, 1] * d2[:, 0]
    ok = np.abs(det) > 1e-9
    dv = (-d2[:, 0, None] * e1 + d1[:, 0, None] * e2) / np.where(ok, det, 1)[:, None]
    fn = np.cross(e1, e2)
    area = 0.5 * np.linalg.norm(fn, axis=1)
    nrm = fn / np.maximum(2 * area[:, None], 1e-12)
    # (no usable uv: the triangle's longest edge)
    L = [np.linalg.norm(e1, axis=1), np.linalg.norm(e2, axis=1), np.linalg.norm(c - b, axis=1)]
    longest = np.where(L[0] >= np.maximum(L[1], L[2]), 0, np.where(L[1] >= L[2], 1, 2))
    alt = np.where(longest[:, None] == 0, e1, np.where(longest[:, None] == 1, e2, c - b))
    bad = ~ok | (np.linalg.norm(dv, axis=1) < 1e-9)
    dv[bad] = alt[bad]
    dv -= np.sum(dv * nrm, 1, keepdims=True) * nrm
    dv /= np.maximum(np.linalg.norm(dv, axis=1, keepdims=True), 1e-12)
    n = rng.poisson(area * per_sq_in) + 1
    ti = np.repeat(np.arange(len(T)), n)
    u, v = rng.random(len(ti)), rng.random(len(ti))
    f = u + v > 1
    u[f], v[f] = 1 - u[f], 1 - v[f]
    S = a[ti] + u[:, None] * e1[ti] + v[:, None] * e2[ti]
    return S, nrm[ti], dv[ti], ti


class Surface:
    def __init__(self, P, T, UV):
        self.S, self.N, self.D, self.tri = field(P, T, UV)
        self.kd = cKDTree(self.S)

    def at(self, p, d_prev=None, k=10):
        """The surface near p: projected point, normal, strand direction (signed like d_prev), distance to it."""
        dist, idx = self.kd.query(p, k=k)
        w = 1.0 / np.maximum(dist, 0.02)
        D = self.D[idx]
        if d_prev is not None:
            D = D * np.sign(D @ d_prev + 1e-9)[:, None]
        else:
            ref = D[0]
            D = D * np.sign(D @ ref + 1e-9)[:, None]
        N = self.N[idx]
        # normals may face either way on two-sided cards: agree with the nearest
        N = N * np.sign(N @ N[0] + 1e-9)[:, None]
        n = (N * w[:, None]).sum(0); n /= max(np.linalg.norm(n), 1e-9)
        d = (D * w[:, None]).sum(0)
        d -= (d @ n) * n
        dl = np.linalg.norm(d)
        q = (self.S[idx] * w[:, None]).sum(0) / w.sum()
        pp = p - ((p - q) @ n) * n
        return pp, n, (d / dl if dl > 1e-9 else None), dist[0]


def trace(surf, seed, h=0.12, max_len=40.0, off_tol=0.22, stop_kd=None, stop_d=0.2, own_min=6):
    """Both ways from seed along the field. Returns the polyline (n, 3) and the surface normals along it."""
    p0, n0, d0, _ = surf.at(seed)
    if d0 is None:
        return None, None
    halves = []
    for sgn in (1, -1):
        pts, nrs = [], []
        p, d = p0.copy(), d0 * sgn
        L = 0.0
        turn = 0.0
        while L < max_len and turn < 2.2 * np.pi:
            q = p + d * h
            q, n, dn, dist = surf.at(q, d)
            if dn is None or dist > off_tol:
                break
            if dn @ d < 0.3:                         # (a fold back on itself: stop)
                break
            if stop_kd is not None and len(pts) > own_min:
                dd, _ = stop_kd.query(q)
                if dd < stop_d:
                    break
            pts.append(q); nrs.append(n)
            turn += np.arccos(np.clip(dn @ d, -1, 1))
            p, d = q, dn
            L += h
        halves.append((pts, nrs))
    pts = halves[1][0][::-1] + [p0] + halves[0][0]
    nrs = halves[1][1][::-1] + [n0] + halves[0][1]
    if len(pts) < 4:
        return None, None
    return np.array(pts), np.array(nrs)


def streamlines(surf, sep=0.55, test=0.22, h=0.12, min_len=0.8, seed=5, max_seeds=4000):
    """Evenly spaced streamlines over the whole surface: seeds at random samples, each traced unless it starts
    within `sep` of one already traced; a line stops within `test` of another."""
    rng = np.random.default_rng(seed)
    order = rng.permutation(len(surf.S))[:max_seeds * 4]
    lines, norms = [], []
    acc = np.zeros((0, 3))
    kd = None
    tried = 0
    for i in order:
        if tried >= max_seeds:
            break
        s = surf.S[i]
        if kd is not None and kd.query(s)[0] < sep:
            continue
        tried += 1
        L, N = trace(surf, s, h=h, stop_kd=kd, stop_d=test)
        if L is None:
            continue
        ln = np.sum(np.linalg.norm(L[1:] - L[:-1], axis=1))
        if ln < min_len:
            continue
        lines.append(L); norms.append(N)
        acc = np.r_[acc, L]
        kd = cKDTree(acc)
    return lines, norms
