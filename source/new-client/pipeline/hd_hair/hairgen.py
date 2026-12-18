"""HD hair builder: grows hair styles on a race's HD head.

Everything is in figure space (inches, z up, the face looks toward -y). A style is a list of parts:
  scalp cap, loose clumps (draped under gravity, collide with head/ears/body), paths combed to a tie point,
  tails hanging from a tie (ponytail), braids. Each clump is a chain of points (its physics lock) and a
  tapered, ridged ribbon mesh with UVs along the strand.
"""
import numpy as np
from scipy.spatial import cKDTree

RNG = np.random.default_rng(7)
ATLAS = 6          # texture columns: 0-3 strand cards, 4 the scalp cap, 5 the band's leather
CAP_COL, BAND_COL = 4, 5


# ---------------------------------------------------------------- mesh helpers
def vnormals(P, T):
    N = np.zeros_like(P)
    fn = np.cross(P[T[:, 1]] - P[T[:, 0]], P[T[:, 2]] - P[T[:, 0]])
    for k in range(3):
        np.add.at(N, T[:, k], fn)
    return N / np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-12)


def sample(P, T, per_sq_in, rng):
    a, b, c = P[T[:, 0]], P[T[:, 1]], P[T[:, 2]]
    fn = np.cross(b - a, c - a)
    area = 0.5 * np.linalg.norm(fn, axis=1)
    n = rng.poisson(area * per_sq_in) + 1
    ti = np.repeat(np.arange(len(T)), n)
    u, v = rng.random(len(ti)), rng.random(len(ti))
    f = u + v > 1
    u[f], v[f] = 1 - u[f], 1 - v[f]
    S = a[ti] + u[:, None] * (b[ti] - a[ti]) + v[:, None] * (c[ti] - a[ti])
    N = fn[ti] / np.maximum(np.linalg.norm(fn[ti], axis=1, keepdims=True), 1e-12)
    return S, N


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


# ---------------------------------------------------------------- the head
class Head:
    def __init__(self, path):
        z = np.load(path) if isinstance(path, str) else path        # (or a dict of the same arrays)
        self.z = z
        self.P = z['head__hd__P']; self.T = z['head__hd__T']
        P = self.P
        E = z['head__hd_eyes__P']
        self.eye_top = E[:, 2].max(); self.eye_y = E[:, 1].min()
        top = P[P[:, 2] > self.eye_top]
        A = np.c_[2 * top, np.ones(len(top))]
        s = np.linalg.lstsq(A, (top ** 2).sum(1), rcond=None)[0]
        self.c = s[:3].copy(); self.c[0] = 0.0
        self.r = float(np.sqrt(s[3] + s[:3] @ s[:3]))
        # make the head normals point outward
        N = vnormals(P, self.T)
        if np.mean(np.sum(N * (P - self.c), 1)) < 0:
            self.T = self.T[:, ::-1]
        # ears: the side-most points between eye level and 4" below it
        m = (P[:, 2] > self.eye_top - 4) & (P[:, 2] < self.eye_top + 2.5)
        side = np.abs(P[:, 0])
        thr = np.percentile(side[m], 97)
        ear = P[m & (side > thr)]
        er = ear[ear[:, 0] > 0]
        self.ear_c = er.mean(0)
        self.ear_top = er[:, 2].max(); self.ear_bot = er[:, 2].min()
        self.ear_back = er[:, 1].max(); self.ear_front = er[:, 1].min()
        self.ear_tip = er[np.argmax(er[:, 0])]
        # colliders: head (with ears) densely, the torso less densely
        rng = np.random.default_rng(1)
        Sh, Nh = sample(P, self.T, 60, rng)
        B = z['body__P']; BT = z['body__T']
        BN = vnormals(B, BT)
        if np.mean(np.sum(BN * (B - np.array([0, 0, B[:, 2].mean()])), 1)) < 0:
            BT = BT[:, ::-1]
        self.B, self.BT = B, BT
        Sb, Nb = sample(B, BT, 14, rng)
        keep = Sb[:, 2] < self.eye_top - 3.0      # the body's own neck stub is inside the head's neck
        self.S = np.r_[Sh, Sb[keep]]; self.N = np.r_[Nh, Nb[keep]]
        self.is_head = np.r_[np.ones(len(Sh), bool), np.zeros(keep.sum(), bool)]
        self.kd = cKDTree(self.S)
        # scalp radius field (az, el) from the head samples, ears left out
        d = Sh - self.c
        rr = np.linalg.norm(d, axis=1)
        az = np.degrees(np.arctan2(d[:, 0], -d[:, 1])); el = np.degrees(np.arcsin(d[:, 2] / rr))
        self.AZ = np.linspace(-180, 180, 145); self.EL = np.linspace(-80, 90, 69)
        R = np.full((len(self.EL), len(self.AZ)), np.nan)
        ia = np.clip(np.round((az + 180) / 2.5).astype(int), 0, 144)
        ie = np.clip(np.round((el + 80) / 2.5).astype(int), 0, 68)
        earq = np.c_[np.sign(Sh[:, 0]) * self.ear_c[0], np.full(len(Sh), self.ear_c[1]), np.full(len(Sh), self.ear_c[2])]
        earm = np.linalg.norm(Sh - earq, axis=1) < 1.3
        for a, e, v, ok in zip(ia, ie, rr, ~earm):
            if ok and (np.isnan(R[e, a]) or v > R[e, a]):
                R[e, a] = v
        # fill holes: column-wise interpolation then smooth
        for a in range(R.shape[1]):
            col = R[:, a]; good = ~np.isnan(col)
            if good.sum() > 2:
                R[:, a] = np.interp(np.arange(len(col)), np.where(good)[0], col[good])
        R[:, 0] = R[:, -1] = 0.5 * (R[:, 0] + R[:, -1])
        for _ in range(2):
            R = 0.25 * (np.roll(R, 1, 1) + np.roll(R, -1, 1) + 2 * R)
        self.R = R
        # landmarks in angles
        self.ear_az, self.ear_el = self.angles(self.ear_c)
        _, self.ear_el_top = self.angles(np.array([self.ear_c[0], self.ear_c[1], self.ear_top]))
        _, self.brow_el = self.angles(np.array([0, self.eye_y, self.eye_top + 0.55]))
        self.line_tab = None
        self.face_guard = False
        # a neck capsule: the sampled neck is thin enough for a chain to step through it
        nz = self.eye_top - 5.5
        ring = P[np.abs(P[:, 2] - nz) < 0.4]
        ctr = np.array([0.0, 0.5 * (ring[:, 1].min() + ring[:, 1].max()), nz])
        rad = 0.5 * min(ring[:, 0].max() - ring[:, 0].min(), ring[:, 1].max() - ring[:, 1].min())
        self.neck_a = np.array([0.0, ctr[1], nz - 4.0]); self.neck_b = np.array([0.0, ctr[1] + 0.2, self.c[2] - 0.5])
        self.neck_r = float(rad) * 0.92
        F = P[(P[:, 1] < self.eye_y + 2.2)]
        zs = np.linspace(self.eye_top - 6, self.eye_top + 1.5, 16)
        self.face_tab = np.array([(z, np.abs(F[np.abs(F[:, 2] - z) < 0.5][:, 0]).max() + 0.3 if (np.abs(F[:, 2] - z) < 0.5).any() else 1.5) for z in zs])
        f = P[(np.abs(P[:, 0]) < 0.4) & (P[:, 1] < self.eye_y + 1.2)]
        self.chin_z = float(f[:, 2].min())

    def adopt_hairline(self, ref):
        """Copy a reference head's hairline through the shared HD-head UV layout (same MakeHuman base),
        so it sits in the same place relative to the brow, temples, ears and nape on every race."""
        raz, rel = ref.angles(ref.P)
        lab = rel >= ref.hairline(raz)
        uvr = ref.z['head__hd__UV']; uv = self.z['head__hd__UV']
        d, i = cKDTree(uvr).query(uv)
        mine = lab[i]
        az, el = self.angles(self.P)
        bins = np.arange(0, 181, 4.0)
        tab = []
        a = np.abs(az)
        for b0 in bins:
            m = (np.abs(a - b0) < 4.0)
            sc = el[m & mine]; ns = el[m & ~mine]
            if len(sc) and len(ns):
                # the boundary: between the lowest scalp vertex and the highest non-scalp vertex below it
                lo = np.percentile(sc, 3)
                below = ns[ns < lo + 3]
                tab.append((b0, 0.5 * (lo + (below.max() if len(below) else lo - 2))))
        tab = np.array(tab)
        k = np.array([0.25, 0.5, 0.25])
        tab[1:-1, 1] = np.convolve(tab[:, 1], k, 'same')[1:-1]
        self.line_tab = tab
        self.scalp_lab = mine

    # direction <-> angles (az 0 = front, +90 = +x side, 180 = back)
    @staticmethod
    def dirv(az, el):
        a, e = np.radians(az), np.radians(el)
        return np.stack([np.sin(a) * np.cos(e), -np.cos(a) * np.cos(e), np.sin(e)], -1)

    def angles(self, p):
        d = np.asarray(p, float) - self.c
        r = np.linalg.norm(d, axis=-1)
        return np.degrees(np.arctan2(d[..., 0], -d[..., 1])), np.degrees(np.arcsin(d[..., 2] / r))

    def radius(self, az, el):
        az = np.asarray(az, float); el = np.asarray(el, float)
        fa = (((az + 180) % 360)) / 2.5; fe = np.clip((el + 80) / 2.5, 0, 67.999)
        a0 = np.floor(fa).astype(int) % 144; e0 = np.floor(fe).astype(int)
        ta = fa - np.floor(fa); te = fe - e0
        R = self.R
        return ((1 - ta) * (1 - te) * R[e0, a0] + ta * (1 - te) * R[e0, a0 + 1] +
                (1 - ta) * te * R[e0 + 1, a0] + ta * te * R[e0 + 1, a0 + 1])

    def scalp(self, az, el, off=0.0):
        return self.c + self.dirv(az, el) * (self.radius(az, el) + off)[..., None]

    def surf_normal(self, X):
        dist, idx = self.kd.query(X, k=6)
        n = self.N[idx].sum(1)
        return n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)

    def collide(self, X, off, reach=2.5, head_only=False):
        """Push points out to `off` above the nearest collider surface (vectorised, X is (..., 3))."""
        sh = X.shape; X = X.reshape(-1, 3)
        off = np.broadcast_to(np.asarray(off, float), sh[:-1]).reshape(-1)
        dist, idx = self.kd.query(X, k=3)
        s = self.S[idx].mean(1); n = self.N[idx].sum(1)
        n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
        d = np.sum((X - s) * n, 1)
        m = (d < off) & (dist[:, 0] < reach)
        if head_only:
            m &= self.is_head[idx[:, 0]]
        X = X.copy()
        X[m] += (off[m] - d[m])[:, None] * n[m]
        # neck capsule
        ab = self.neck_b - self.neck_a
        t = np.clip(((X - self.neck_a) @ ab) / (ab @ ab), 0, 1)
        q = self.neck_a + t[:, None] * ab
        v = X - q; dv = np.linalg.norm(v, axis=1)
        need = self.neck_r + off
        mm = dv < need
        if mm.any():
            dirn = np.where(dv[mm, None] > 1e-6, v[mm] / np.maximum(dv[mm, None], 1e-6), np.array([0, 1.0, 0]))
            X[mm] = q[mm] + dirn * need[mm, None]
        if self.face_guard:
            # keep loose hair out of the face: in front of the face, below the brow, push it out sideways
            fy = self.eye_y + 1.4
            zt = self.eye_top + 0.6; zb = self.chin_z - 0.8
            half = np.interp(X[:, 2], self.face_tab[:, 0], self.face_tab[:, 1])
            inb = (X[:, 1] < fy) & (X[:, 2] < zt) & (X[:, 2] > zb) & (np.abs(X[:, 0]) < half)
            if inb.any():
                sgn = np.where(X[inb, 0] >= 0, 1.0, -1.0)
                X[inb, 0] = sgn * half[inb]
        return X.reshape(sh)

    # the hairline: lowest elevation of rooted scalp at each azimuth
    def hairline(self, az, front=0.0, side=0.0, nape=0.0):
        """front/side/nape shift the line (degrees; + = higher, i.e. less hair)."""
        ea, et = abs(self.ear_az), self.ear_el_top
        b = self.brow_el
        if self.line_tab is not None:
            tab = self.line_tab.copy()
            tab[:, 1] += np.interp(tab[:, 0], [0, 50, 70, 90, 120, 140, 180], [front, front, front * 0.5 + side * 0.5, side, side * 0.3 + nape * 0.3, nape, nape])
            return np.interp(np.abs(np.asarray(az, float)), tab[:, 0], tab[:, 1])
        pts = np.array([
            (0, b + 40 + front), (22, b + 38 + front), (42, b + 31 + front),        # forehead, temple point
            (56, b + 22 + front * 0.6), (68, b + 8 + front * 0.3),                  # temple
            (ea - 18, et - 3 + side), (ea - 15, et - 17 + side), (ea - 10, et - 16 + side),  # sideburn in front of the ear
            (ea - 5, et + 4), (ea + 8, et + 6), (ea + 20, et + 1),                  # arch over the ear
            (ea + 30, et - 13 + nape * 0.5), (ea + 42, et - 24 + nape),              # mastoid drop behind the ear
            (155, et - 30 + nape), (172, et - 36 + nape), (180, et - 38 + nape)])    # nape, a soft V
        a = np.abs(np.asarray(az, float))
        return np.interp(a, pts[:, 0], pts[:, 1])


# ---------------------------------------------------------------- strand chains
def drape(head, X, off, pin=2, iters=220, grav=0.05, stiff=0.18, curl=None):
    """Settle chains X (n, k, 3) under gravity: fixed segment lengths, smoothing (bend stiffness), collisions.
    The first `pin` points of each chain are fixed (root + emergence direction)."""
    X = X.copy()
    seg = np.linalg.norm(X[:, 1:] - X[:, :-1], axis=2)
    n, k, _ = X.shape
    w = np.ones(k); w[:pin] = 0
    off = np.broadcast_to(np.asarray(off, float)[..., None] if np.ndim(off) else off, (n, k)) if np.ndim(off) < 2 else off
    for it in range(iters):
        X[:, pin:, 2] -= grav * seg.mean()
        # bend: pull interior points toward their neighbours' midpoint
        mid = 0.5 * (X[:, :-2] + X[:, 2:])
        X[:, 1:-1] += (stiff * w[1:-1])[None, :, None] * (mid - X[:, 1:-1])
        # lengths, root outward (Gauss-Seidel)
        for i in range(1, k):
            d = X[:, i] - X[:, i - 1]
            L = np.linalg.norm(d, axis=1, keepdims=True)
            corr = d * (1 - seg[:, i - 1:i] / np.maximum(L, 1e-9))
            if i < pin:
                continue
            X[:, i] -= corr
        X[:, pin:] = head.collide(X[:, pin:], off[:, pin:])
    return X


def resample(X, m, ends=None):
    """Chains (n, k, 3) -> (n, m, 3), Catmull-Rom through the points, even by arc length.
    ends: optional per-chain fraction (0..1] of the length to keep (a cut)."""
    n, k, _ = X.shape
    P = np.concatenate([2 * X[:, :1] - X[:, 1:2], X, 2 * X[:, -1:] - X[:, -2:-1]], 1)
    fine = []
    sub = 6
    for i in range(k - 1):
        p0, p1, p2, p3 = P[:, i], P[:, i + 1], P[:, i + 2], P[:, i + 3]
        for s in range(sub):
            t = s / sub
            fine.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3))
    fine.append(X[:, -1])
    F = np.stack(fine, 1)
    sl = np.r_[np.zeros((n, 1)).T, np.cumsum(np.linalg.norm(F[:, 1:] - F[:, :-1], axis=2), 1).T].T
    out = np.empty((n, m, 3))
    for j in range(n):
        tt = np.linspace(0, sl[j, -1] * (1.0 if ends is None else ends[j]), m)
        for c in range(3):
            out[j, :, c] = np.interp(tt, sl[j], F[j, :, c])
    return out


# ---------------------------------------------------------------- the style container
class Hair:
    def __init__(self, head, name):
        self.head = head; self.name = name
        self.P, self.T, self.UV, self.TG, self.VC = [], [], [], [], []
        self.NM, self.VCH, self.VARC, self.VTINT = [], [], [], []
        self.chains = []         # physics: dict(points (k,3) root..tip, kind loose/tail/braid, leave (arc where it leaves the scalp))
        self.locks = []          # physics: list of dict(points=(k,3), width, mass, tied)
        self.extra = []          # props (hair band...) as separate meshes
        self.nv = 0

    def add_mesh(self, P, T, UV, TG, VC, NM=None, chain=-1, arc=None, tint=1.0):
        self.P.append(P); self.T.append(T + self.nv); self.UV.append(UV); self.TG.append(TG); self.VC.append(VC)
        self.NM.append(NM if NM is not None else np.zeros_like(P))
        self.VCH.append(np.full(len(P), chain, np.int32))
        self.VARC.append(np.zeros(len(P)) if arc is None else np.asarray(arc, float))
        self.VTINT.append(np.full(len(P), tint))
        self.nv += len(P)

    def new_chain(self, points, kind, leave=0.0, **kw):
        self.chains.append(dict(points=np.asarray(points, float), kind=kind, leave=float(leave), **kw))
        return len(self.chains) - 1

    def mesh(self):
        return dict(P=np.concatenate(self.P), T=np.concatenate(self.T), UV=np.concatenate(self.UV),
                    tangent=np.concatenate(self.TG), vcol=np.concatenate(self.VC))

    # ---- ribbons ------------------------------------------------------------
    def ribbon(self, C, width, ridge=0.18, col=0, ao=(0.55, 1.0), twist=0.0, root_pinch=0.55, tip=0.12, cols=None,
               shade=1.0, outward=None, profile=None, chain=-1, arc0=0.0, arcs=None):
        """C: (m, 3) centre line root->tip. Builds a 3-wide ^ strip (5 verts across for wide ones)."""
        h = self.head
        m = len(C)
        t = np.gradient(C, axis=0); t /= np.maximum(np.linalg.norm(t, axis=1, keepdims=True), 1e-9)
        if outward is None:
            ax = np.c_[np.full(m, h.c[0]), np.full(m, h.c[1]), np.minimum(C[:, 2], h.c[2])]
            o = C - ax
        else:
            o = np.broadcast_to(outward, C.shape).copy()
        o -= np.sum(o * t, 1, keepdims=True) * t
        o /= np.maximum(np.linalg.norm(o, axis=1, keepdims=True), 1e-9)
        sd = np.cross(t, o)
        if twist:
            ang = twist * np.linspace(0, 1, m)
            ca, sa = np.cos(ang)[:, None], np.sin(ang)[:, None]
            sd, o = ca * sd + sa * o, -sa * sd + ca * o
        s = np.linspace(0, 1, m)
        if profile is None:
            wp = root_pinch + (1.35 - root_pinch) * smoothstep(0, 0.3, s)   # clumps spread as they leave the root
            wp *= 1 - (1 - tip) * smoothstep(0.6, 1.0, s)
        else:
            wp = profile(s)
        hw = 0.5 * width * wp
        acr = np.array([-1, 0, 1.0])
        lift = np.array([0, 1, 0.0]) * ridge
        P = (C[:, None] + acr[None, :, None] * hw[:, None, None] * sd[:, None] + (lift[None, :, None] * hw[:, None, None]) * o[:, None])
        P = P.reshape(-1, 3)
        k = len(acr)
        T = []
        for i in range(m - 1):
            for j in range(k - 1):
                a = i * k + j; b = a + 1; c = a + k; d = c + 1
                T += [(a, c, b), (b, c, d)]
        T = np.array(T)
        cols = cols or ATLAS
        u = (col + 0.02 + 0.96 * (acr + 1) / 2) / cols
        UV = np.stack(np.meshgrid(u, s), -1).reshape(-1, 2)
        TG = np.repeat(t, k, 0)
        a0, a1 = ao
        aov = (a0 + (a1 - a0) * smoothstep(0, 0.35, s))[:, None] * np.ones(k)
        aov *= (0.82 + 0.18 * (1 - np.abs(acr)))[None, :]
        VC = np.repeat((aov * shade).reshape(-1, 1), 3, 1)
        NM = np.repeat(o, k, 0)
        if arcs is None:
            arcs = arc0 + np.r_[0, np.cumsum(np.linalg.norm(C[1:] - C[:-1], axis=1))]
        self.add_mesh(P, T, UV, TG, VC, NM, chain, np.repeat(arcs, k))

    def tube(self, C, radius, sides=6, col=0, ao=(0.6, 1.0), shade=1.0, profile=None, cols=None, chain=-1, arcs=None):
        cols = cols or ATLAS
        m = len(C)
        t = np.gradient(C, axis=0); t /= np.maximum(np.linalg.norm(t, axis=1, keepdims=True), 1e-9)
        ref = np.array([0, 0, 1.0])
        a = np.cross(t, ref); bad = np.linalg.norm(a, axis=1) < 1e-3
        a[bad] = np.cross(t[bad], [1, 0, 0])
        a /= np.linalg.norm(a, axis=1, keepdims=True); b = np.cross(t, a)
        s = np.linspace(0, 1, m)
        rad = radius if profile is None else radius * profile(s)
        rad = np.broadcast_to(rad, (m,))
        ang = np.linspace(0, 2 * np.pi, sides + 1)
        P = C[:, None] + rad[:, None, None] * (np.cos(ang)[None, :, None] * a[:, None] + np.sin(ang)[None, :, None] * b[:, None])
        k = sides + 1
        T = []
        for i in range(m - 1):
            for j in range(sides):
                p = i * k + j; q = p + 1; r_ = p + k; w = r_ + 1
                T += [(p, r_, q), (q, r_, w)]
        u = (col + 0.02 + 0.96 * ang / (2 * np.pi)) / cols
        UV = np.stack(np.meshgrid(u, s), -1).reshape(-1, 2)
        TG = np.repeat(t, k, 0)
        aov = (ao[0] + (ao[1] - ao[0]) * smoothstep(0, 0.35, s))
        VC = np.repeat((np.repeat(aov, k) * shade)[:, None], 3, 1)
        NM = (np.cos(ang)[None, :, None] * a[:, None] + np.sin(ang)[None, :, None] * b[:, None]).reshape(-1, 3)
        if arcs is None:
            arcs = np.r_[0, np.cumsum(np.linalg.norm(C[1:] - C[:-1], axis=1))]
        self.add_mesh(P.reshape(-1, 3), np.array(T), UV, TG, VC, NM, chain, np.repeat(arcs, k))

    # ---- scalp cap ---------------------------------------------------------------
    def cap(self, off=0.04, line=None, fade_deg=7.0):
        """A copy of the head's scalp inside the hairline, pushed out a little. v runs from 0 at the hairline."""
        h = self.head
        line = line or {}
        az, el = h.angles(h.P)
        hl = h.hairline(az, **line)
        above = el - hl
        N = vnormals(h.P, h.T)
        keep_v = above > -1.5
        tm = keep_v[h.T].all(1)
        T = h.T[tm]
        used = np.unique(T)
        remap = -np.ones(len(h.P), int); remap[used] = np.arange(len(used))
        P = h.P[used] + N[used] * off
        UV = np.c_[(CAP_COL + 0.02 + 0.96 * ((az[used] + 180) / 360)) / ATLAS, np.clip(above[used] / fade_deg, 0, 1) * 0.5]
        TG = np.cross(N[used], np.c_[np.cos(np.radians(az[used])), np.sin(np.radians(az[used])), np.zeros(len(used))])
        TG /= np.maximum(np.linalg.norm(TG, axis=1, keepdims=True), 1e-9)
        VC = np.full((len(used), 3), 0.8)
        self.cap_mesh = dict(P=P, T=remap[T], UV=UV, tangent=TG, vcol=VC)
        self.add_mesh(P, remap[T], UV, TG, VC, N[used])

    # ---- loose hair ------------------------------------------------------------
    def loose(self, roots, length, comb, lift=3.0, width=0.75, layer=0, k=14, grav=0.05, stiff=0.18, col_seed=0,
              ridge=0.2, shade=1.0, tip=0.12, wave=0.0, free_from=None, tied=False, lock=True, twist=0.0, cut_z=None,
              cut_jit=0.25, kind='loose'):
        """roots: (n,2) az/el. comb(az, el) -> unit tangent direction the hair leaves the root in (figure space).
        Returns the draped chains."""
        h = self.head
        roots = np.asarray(roots, float)
        n = len(roots)
        off = 0.04 + 0.11 * layer
        R0 = h.scalp(roots[:, 0], roots[:, 1], off)
        nrm = h.surf_normal(R0)
        d0 = comb(roots[:, 0], roots[:, 1])
        d0 = d0 - np.sum(d0 * nrm, 1, keepdims=True) * nrm
        d0 /= np.maximum(np.linalg.norm(d0, axis=1, keepdims=True), 1e-9)
        d0 = np.cos(np.radians(lift)) * d0 + np.sin(np.radians(lift)) * nrm
        L = np.broadcast_to(np.asarray(length, float), (n,))
        seg = L / (k - 1)
        X = np.zeros((n, k, 3)); X[:, 0] = R0
        # initial guess: follow the scalp along the comb direction, then fall
        for i in range(1, k):
            if i == 1:
                X[:, 1] = R0 + d0 * seg[:, None]
                continue
            dirp = X[:, i - 1] - X[:, i - 2]
            dirp /= np.linalg.norm(dirp, axis=1, keepdims=True)
            dirp = 0.8 * dirp + 0.2 * np.array([0, 0, -1.0])
            dirp /= np.linalg.norm(dirp, axis=1, keepdims=True)
            X[:, i] = h.collide(X[:, i - 1] + dirp * seg[:, None], off)
        X = drape(h, X, off, pin=2, grav=grav, stiff=stiff)
        if wave:
            ph = RNG.random(n) * 6.28
            s = np.linspace(0, 1, k)
            side = np.cross(X[:, -1] - X[:, 0], np.array([0, 0, 1.0]))
            side /= np.maximum(np.linalg.norm(side, axis=1, keepdims=True), 1e-9)
            X += (wave * smoothstep(0.25, 1, s)[None, :, None] * np.sin(s[None, :] * 9 + ph[:, None])[..., None]) * side[:, None]
        ends = None
        if cut_z is not None:
            # a blunt-ish cut: keep each chain down to where it first falls below cut_z (plus a little jitter)
            F = resample(X, 6 * k)
            cz = cut_z(roots[:, 0], roots[:, 1]) + cut_jit * (RNG.random(n) - 0.5)
            ends = np.ones(n)
            for j in range(n):
                below = np.where(F[j, :, 2] < cz[j])[0]
                below = below[below > 3]
                if len(below):
                    ends[j] = max(below[0] / (6 * k - 1), 0.08)
            # the physics chain follows the cut too
            Xc = resample(X, k, ends)
        else:
            Xc = X
        Cs = resample(X, k + 4, ends)
        X = Xc
        for j in range(n):
            # where it leaves the scalp: from there down it moves
            dh, ih = h.kd.query(Cs[j])
            onhead = h.is_head[ih] & (dh < off + 0.3)
            seg_l = np.r_[0, np.cumsum(np.linalg.norm(Cs[j][1:] - Cs[j][:-1], axis=1))]
            off_idx = np.where(~onhead)[0]
            leave = seg_l[off_idx[0]] if len(off_idx) else seg_l[-1]
            cid = self.new_chain(X[j], kind, leave, root=roots[j], layer=layer, width=width)
            self.ribbon(Cs[j], width * (0.85 + 0.3 * RNG.random()), ridge=ridge, col=int(RNG.integers(4)),
                        ao=(min(0.78 + 0.15 * layer, 0.97), 1.0), shade=shade * (0.9 + 0.1 * min(layer, 1)), tip=tip,
                        twist=twist * (RNG.random() - 0.5), chain=cid)
            if lock:
                self.locks.append(dict(points=X[j], width=width, tied=tied, root=roots[j]))
        return X

    def comb_to(self, roots, tie, layer=0, k=10, width=0.7, ridge=0.15, shade=0.95):
        """Hair combed flat over the scalp from each root to the tie point (az, el). These don't move."""
        h = self.head
        roots = np.asarray(roots, float)
        off = 0.08 + 0.1 * layer
        out = []
        for az, el in roots:
            a = h.dirv(az, el); b = h.dirv(*tie)
            om = np.arccos(np.clip(a @ b, -1, 1))
            ts = np.linspace(0, 1, k)
            if om < 1e-4:
                D = np.repeat(a[None], k, 0)
            else:
                D = (np.sin((1 - ts) * om)[:, None] * a + np.sin(ts * om)[:, None] * b) / np.sin(om)
            ang = np.array([h.angles(h.c + d) for d in D])
            # gathered toward the tie: the scalp offset swells a little where the hair bunches
            o = off + 0.12 * smoothstep(0.6, 1.0, ts)
            C = h.scalp(ang[:, 0], ang[:, 1], o)
            C = resample(C[None], k + 2)[0]
            prof = lambda s: (0.7 + 0.3 * smoothstep(0, 0.15, s)) * (1 - 0.65 * smoothstep(0.55, 1.0, s))
            self.ribbon(C, width, ridge=ridge, col=int(RNG.integers(4)), ao=(0.55, 0.9), shade=shade, profile=prof)
            out.append(C)
        return out


def poisson_roots(head, az_range, el_range, spacing, line=None, below=None, rng=None, extra_test=None):
    """Roughly even roots (in degrees) over a patch of the scalp above the hairline."""
    rng = rng or np.random.default_rng(3)
    line = line or {}
    pts = []
    tries = 0
    while tries < 6000:
        tries += 1
        az = rng.uniform(*az_range); el = rng.uniform(*el_range)
        if el < head.hairline(az, **line) + 1.0:
            continue
        if below is not None and el > below(az):
            continue
        if extra_test is not None and not extra_test(az, el):
            continue
        p = head.dirv(az, el)
        if any(np.arccos(np.clip(p @ head.dirv(*q), -1, 1)) < np.radians(spacing) for q in pts):
            continue
        pts.append((az, el))
    return np.array(pts)


# ---------------------------------------------------------------- tied hair: tails, braids, bands
def _frame_at(head, tie):
    p = head.scalp(*tie)
    n = head.dirv(*tie)
    return p, n


def tail(hr, tie, length, radius=0.45, n=18, width=0.8, spread=0.6, out=0.5, wave=0.0, lift=25.0, k=14,
         grav=0.05, stiff=0.22, layer_off=0.0, shade=1.0, cut=None, bulge=1.8, kind='tail'):
    """A ponytail / tuft from the tie point (az, el). The centre line is draped as one tied lock; the clumps
    are laid round it in its own frame, fanning out below the band and narrowing to the tips."""
    h = hr.head
    P0, nrm = _frame_at(h, tie)
    base = P0 + nrm * (out + layer_off)
    up = np.array([0, 0, 1.0])
    a = np.cross(nrm, up); a /= max(np.linalg.norm(a), 1e-9)
    b = np.cross(a, nrm)
    rng = np.random.default_rng(int(abs(tie[0]) * 7 + tie[1] * 13) % 1000 + 1)
    d0 = np.cos(np.radians(lift)) * (-b) + np.sin(np.radians(lift)) * nrm
    seg = length / (k - 1)
    X = np.zeros((1, k, 3)); X[0, 0] = base; X[0, 1] = base + d0 * seg
    for i in range(2, k):
        d = X[0, i - 1] - X[0, i - 2]; d /= np.linalg.norm(d)
        d = 0.8 * d + 0.2 * np.array([0, 0, -1.0]); d /= np.linalg.norm(d)
        X[0, i] = X[0, i - 1] + d * seg
    X = drape(h, X, np.full((1, k), radius * bulge * 0.8), pin=2, grav=grav, stiff=stiff)
    C = resample(X, 3 * k)[0]
    m = len(C)
    t = np.gradient(C, axis=0); t /= np.linalg.norm(t, axis=1, keepdims=True)
    # frame along the centre line (parallel transport from the band)
    fa = np.zeros((m, 3)); fb = np.zeros((m, 3))
    ref = a - (a @ t[0]) * t[0]; ref /= np.linalg.norm(ref)
    for i in range(m):
        if i:
            ref = fa[i - 1] - (fa[i - 1] @ t[i]) * t[i]; ref /= max(np.linalg.norm(ref), 1e-9)
        fa[i] = ref; fb[i] = np.cross(t[i], ref)
    s = np.linspace(0, 1, m)
    cid = hr.new_chain(X[0], kind, 0.0, root=tie, width=radius * 2)
    rad = radius * (1 + (bulge - 1) * smoothstep(0.0, 0.25, s)) * (1 - 0.55 * smoothstep(0.3, 1.0, s))
    for j in range(n):
        th = 2 * np.pi * j / n + rng.normal(0, 0.25)
        rr = np.sqrt(rng.uniform(0.25, 1.0))
        tw = th + rng.normal(0, 0.5) * s * 2.0 + (wave * 3.0 * np.sin(s * 6 + rng.uniform(0, 6)) if wave else 0)
        Lf = rng.uniform(0.72, 1.0)
        Cj = C + (rad * rr)[:, None] * (np.cos(tw)[:, None] * fa + np.sin(tw)[:, None] * fb)
        Cj = h.collide(Cj, 0.15)
        ends = np.array([Lf])
        Cj = resample(Cj[None], k + 4, ends)[0]
        prof = lambda s_: (0.5 + 0.8 * smoothstep(0, 0.2, s_)) * (1 - 0.6 * smoothstep(0.7, 1, s_))
        out_dir = Cj - resample(C[None], k + 4, ends)[0]
        hr.ribbon(Cj, width * (0.85 + 0.3 * rng.random()), ridge=0.25, col=int(rng.integers(4)), ao=(0.72, 1.0),
                  shade=shade * (0.9 + 0.1 * rr), profile=prof, outward=out_dir + 1e-4, chain=cid)
    hr.locks.append(dict(points=X[0], width=radius * 2, tied=True, root=tie, tail=True))
    return X, base, nrm


def band(hr, centre, axis, radius=0.32, width=0.35, sides=12, color=(0.25, 0.16, 0.1), chain=-1, arc=0.0):
    """A wrapped leather hair band: a short thick ring round `axis` at `centre` (in the hair's mesh, on the atlas'
    leather column, untinted)."""
    axis = np.asarray(axis, float); axis /= np.linalg.norm(axis)
    up = np.array([0, 0, 1.0]) if abs(axis[2]) < 0.9 else np.array([1.0, 0, 0])
    a = np.cross(axis, up); a /= np.linalg.norm(a); b = np.cross(axis, a)
    P = []; T = []; NM = []; UV = []
    rows = [(-0.5, radius * 0.92), (-0.35, radius * 1.05), (0.0, radius * 1.1), (0.35, radius * 1.05), (0.5, radius * 0.92)]
    for ri, (h_, r) in enumerate(rows):
        for i in range(sides + 1):
            t = 2 * np.pi * i / sides
            d = np.cos(t) * a + np.sin(t) * b
            P.append(centre + axis * h_ * width + r * d)
            NM.append(d)
            UV.append(((BAND_COL + 0.05 + 0.9 * i / sides) / ATLAS, 0.1 + 0.8 * ri / (len(rows) - 1)))
    k = sides + 1
    for j in range(len(rows) - 1):
        for i in range(sides):
            p = j * k + i; q = p + 1
            T += [(p, p + k, q), (q, p + k, q + k)]
    P = np.array(P); n = len(P)
    hr.add_mesh(P, np.array(T), np.array(UV), np.tile(axis, (n, 1)), np.full((n, 3), 0.9), np.array(NM), chain,
                np.full(n, arc), tint=0.0)


def braid(hr, tie, length, thick=0.55, k=16, crossings=9, shade=1.0, tuft=2.2, grav=0.05):
    """A three-strand plait hanging from the tie: the centre line is draped first (it collides with the
    neck and back as one thick piece), then three strands weave round it. One heavy physics lock."""
    h = hr.head
    P0, nrm = _frame_at(h, tie)
    start = P0 + nrm * (thick * 0.9)
    seg = length / (k - 1)
    d0 = -np.array([0, 0, 1.0]) * 0.8 + nrm * 0.45; d0 /= np.linalg.norm(d0)
    X = np.zeros((1, k, 3)); X[0, 0] = start; X[0, 1] = start + d0 * seg
    for i in range(2, k):
        X[0, i] = X[0, i - 1] + np.array([0, 0, -1.0]) * seg
    X = drape(h, X, np.full((1, k), thick * 0.95), pin=2, grav=grav, stiff=0.3)
    C = resample(X, 6 * k)[0]
    m = len(C)
    cid = hr.new_chain(X[0], 'braid', 0.0, root=tie, width=thick * 2)
    arcC = np.r_[0, np.cumsum(np.linalg.norm(C[1:] - C[:-1], axis=1))]
    t = np.gradient(C, axis=0); t /= np.linalg.norm(t, axis=1, keepdims=True)
    o = C - np.c_[np.full(m, h.c[0]), np.full(m, h.c[1]), np.minimum(C[:, 2], h.c[2])]
    o -= np.sum(o * t, 1, keepdims=True) * t; o /= np.maximum(np.linalg.norm(o, axis=1, keepdims=True), 1e-9)
    sd = np.cross(t, o)
    s = np.linspace(0, 1, m)
    taper = 1 - 0.45 * smoothstep(0.3, 1.0, s)                 # the plait thins toward the end
    ph = s * crossings * np.pi
    for j in range(3):
        q = ph + 2 * np.pi * j / 3
        lat = 0.55 * thick * taper * np.sin(q)
        dep = 0.28 * thick * taper * np.sin(2 * q)
        Sj = C + sd * lat[:, None] + o * dep[:, None]
        prof = lambda s_: (0.75 + 0.25 * smoothstep(0, 0.05, s_)) * (1 - 0.4 * smoothstep(0.3, 1.0, s_))
        hr.tube(Sj, thick * 0.42, sides=6, col=j, ao=(0.85, 1.0), shade=shade * (0.95 + 0.05 * j), profile=prof,
                chain=cid, arcs=arcC)
    # a tie at the end and a loose tuft below it
    end = C[-1]; tend = t[-1]
    band(hr, end - tend * 0.1, tend, radius=thick * 0.45, width=0.3, chain=cid, arc=arcC[-1])
    tuftX, _, _ = (None, None, None)
    rng = np.random.default_rng(3)
    for i in range(7):
        ang = 2 * np.pi * i / 7
        r0 = end + 0.15 * thick * (np.cos(ang) * sd[-1] + np.sin(ang) * o[-1])
        dirv = tend + 0.25 * (np.cos(ang) * sd[-1] + np.sin(ang) * o[-1])
        dirv /= np.linalg.norm(dirv)
        L = tuft * (0.7 + 0.5 * rng.random())
        Ct = np.array([r0 + dirv * L * u + np.array([0, 0, -0.15]) * L * u * u for u in np.linspace(0, 1, 10)])
        prof = lambda s_: (0.4 + 0.9 * smoothstep(0, 0.3, s_)) * (1 - 0.9 * smoothstep(0.5, 1, s_))
        hr.ribbon(Ct, 0.45, ridge=0.2, col=int(rng.integers(4)), ao=(0.8, 1.0), profile=prof, chain=cid, arc0=arcC[-1])
    hr.locks.append(dict(points=X[0], width=thick * 2, tied=True, root=tie, braid=True))
    return C
