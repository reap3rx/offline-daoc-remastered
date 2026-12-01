"""The HD look's age lines, a more detailed pass (owner 2026-11-30: "age lines are kind of amateurish. Would like
another, more detailed pass"). Same channels and face space as marks3.age (hd_age.png): r the first lines (from about
a quarter of the slider), g the middle, b the last, a the age's shade. Lines are drawn as creases - a fine dark core
in a softer fall-off - tapering, broken and wavering, each side drawn on its own (faces aren't mirror images), fans of
crow's feet, several forehead lines, the frown's "11", the lips' fine lines and a crepe of fine creases for the last
years. Face space u -1.6 .. 1.6 across, v 1.4 .. -2.2 down (canonical: eyes 0 at +-0.5, nose -0.65, mouth -1.08,
chin -1.68)."""
import numpy as np, cv2

U0, U1, V0, V1 = -1.6, 1.6, -2.2, 1.4
FS = 0.002
VN, VM, VC = -0.65, -1.08, -1.68


def px(u, v):
    return (u - U0) / FS, (V1 - v) / FS


def canvas():
    return np.zeros((int(round((V1 - V0) / FS)) + 1, int(round((U1 - U0) / FS)) + 1), np.float32)


class Pen:
    """Draws creases: each a polyline of points with a width and strength along it, at 4x sub-pixel precision."""
    def __init__(self):
        self.core = canvas(); self.soft = canvas()

    def stroke(self, pts, w0, w1, k0=1.0, k1=None, n=40):
        pts = np.asarray(pts, float)
        if len(pts) < 2:
            return
        seg = np.r_[0, np.cumsum(np.linalg.norm(np.diff(pts, axis=0), axis=1))]
        t = np.linspace(0, seg[-1], n)
        q = np.c_[np.interp(t, seg, pts[:, 0]), np.interp(t, seg, pts[:, 1])]
        k1 = k0 if k1 is None else k1
        for i in range(n - 1):
            f = i / (n - 2) if n > 2 else 0
            # a crease is deepest a little way in and fades at both ends
            env = np.sin(np.pi * min(1.0, 0.08 + 0.92 * f)) ** 0.35
            w = w0 + (w1 - w0) * f
            k = (k0 + (k1 - k0) * f) * env
            a = px(*q[i]); b = px(*q[i + 1])
            sh = 4
            A = (int(round(a[0] * 16)), int(round(a[1] * 16))); B = (int(round(b[0] * 16)), int(round(b[1] * 16)))
            cv2.line(self.core, A, B, float(k), max(1, int(round(w / FS))), cv2.LINE_AA, sh)
            cv2.line(self.soft, A, B, float(k), max(1, int(round(2.6 * w / FS))), cv2.LINE_AA, sh)

    def done(self):
        c = cv2.GaussianBlur(self.core, (0, 0), 0.7)
        s = cv2.GaussianBlur(self.soft, (0, 0), 3.0)
        return np.clip(np.maximum(c, 0.45 * s), 0, 1.2)


def wavy(rng, a, b, bulge=0.0, wob=0.006, n=14):
    """A to b, bowed by bulge, wavering smoothly (two slow waves of random phase, no zig-zag)."""
    a, b = np.asarray(a, float), np.asarray(b, float)
    d = b - a; nrm = np.array([-d[1], d[0]]) / max(np.linalg.norm(d), 1e-9)
    t = np.linspace(0, 1, n)
    jit = wob * (np.sin(np.pi * (rng.uniform(1.5, 2.5) * t) + rng.uniform(0, 6.28)) + 0.5 * np.sin(np.pi * (rng.uniform(3.5, 5) * t) + rng.uniform(0, 6.28)))
    jit -= jit[0] + (jit[-1] - jit[0]) * t
    return a + d * t[:, None] + nrm * (bulge * np.sin(np.pi * t) + jit)[:, None]


def broken(rng, pts, gaps=1, keep=0.82):
    """A line in pieces: a crease seldom runs unbroken."""
    pts = np.asarray(pts); n = len(pts)
    cuts = sorted(rng.choice(range(3, n - 3), size=min(gaps, max(n - 6, 0)), replace=False)) if n > 8 else []
    out, s = [], 0
    for c in list(cuts) + [n]:
        piece = pts[s:c]
        if len(piece) >= 3 and rng.random() < keep + 0.18:
            out.append(piece)
        s = c + 1
    return out or [pts]


def age(seed=11):
    early, mid, late = Pen(), Pen(), Pen()
    shade = canvas()
    for side in (1, -1):
        rng = np.random.default_rng(seed + (0 if side > 0 else 101))
        S = lambda pts: np.c_[side * np.asarray(pts)[:, 0], np.asarray(pts)[:, 1]]
        j = lambda s=0.012: rng.normal(0, s)
        # --- early: the smile lines, the crow's feet, under the eyes
        nl = wavy(rng, (0.27 + j(), VN + 0.02), (0.47 + j(), VM - 0.12), bulge=-0.07, wob=0.004, n=22)
        early.stroke(S(nl), 0.02, 0.008, 0.75, 0.55)
        for i, ang in enumerate(np.linspace(-34, 24, 5) + rng.normal(0, 3, 5)):
            r = np.radians(ang); L = rng.uniform(0.13, 0.22) * (1.0 if abs(ang) < 20 else 0.8)
            st = np.array([0.8 + 0.015 * i + j(0.006), -0.05 + 0.03 * i + j(0.008)])
            en = st + L * np.array([np.cos(r), np.sin(r)])
            early.stroke(S(wavy(rng, st, en, bulge=0.015 * np.sign(ang + 1e-3), wob=0.004, n=14)), 0.011, 0.004, rng.uniform(0.6, 0.95), 0.3)
        early.stroke(S(wavy(rng, (0.27, -0.125), (0.72, -0.15), bulge=-0.045, wob=0.003, n=18)), 0.008, 0.005, 0.7, 0.45)
        early.stroke(S(wavy(rng, (0.24, -0.21), (0.58, -0.3), bulge=-0.04, wob=0.0015, n=16)), 0.016, 0.01, 0.45, 0.2)   # the tear trough
        if side > 0:
            for v in (0.69, 0.83):
                pts = wavy(rng, (-0.5 + j(0.04), v + 0.03), (0.5 + j(0.04), v + 0.03), bulge=-0.03, wob=0.01, n=30)
                early.stroke(pts, 0.008, 0.005, 0.35, 0.35)
        # --- mid: the forehead's lines, the frown, the marionette lines, the chin's crease, the cheek's groove
        if side > 0:
            for i, v in enumerate((0.62, 0.76, 0.9, 1.04)):
                span = 0.8 - 0.1 * abs(i - 1.5)
                pts = wavy(rng, (-span + j(0.05), v + 0.04 + j(0.015)), (span + j(0.05), v + 0.04 + j(0.015)), bulge=-0.045 + j(0.01), wob=0.012, n=40)
                for piece in broken(rng, pts, gaps=rng.integers(0, 3), keep=0.9):
                    mid.stroke(piece, 0.015, 0.008, rng.uniform(0.65, 0.95), rng.uniform(0.5, 0.9))
        for k, (u, l) in enumerate(((0.06, 0.26), (0.11, 0.18))):
            mid.stroke(S(wavy(rng, (u + j(0.006), 0.2), (u - 0.015 + j(0.008), 0.2 + l), bulge=0.008, wob=0.0008, n=12)),
                       0.012 - 0.003 * k, 0.005, 0.9 - 0.3 * k, 0.4)
        mid.stroke(S(wavy(rng, (0.0, 0.13), (0.1, 0.15), wob=0.002, n=8)), 0.008, 0.004, 0.5, 0.3)   # across the bridge
        mid.stroke(S(wavy(rng, (0.45 + j(0.006), VM - 0.06), (0.52 + j(0.01), VM - 0.42), bulge=0.025, wob=0.003, n=16)), 0.016, 0.007, 0.8, 0.3)
        mid.stroke(S(wavy(rng, (0.02, VM - 0.3), (0.24, VM - 0.25), bulge=-0.02, wob=0.003, n=12)), 0.012, 0.006, 0.6, 0.3)
        mid.stroke(S(wavy(rng, (0.52, -0.36), (0.64, -0.66), bulge=0.03, wob=0.0015, n=14)), 0.02, 0.012, 0.18, 0.08)
        for i, ang in enumerate((-45, 8, 32)):                           # the crow's feet go further
            r = np.radians(ang + rng.normal(0, 4)); st = np.array([0.95, 0.02 + 0.1 * np.sin(r)])
            mid.stroke(S(wavy(rng, st, st + 0.1 * np.array([np.cos(r), np.sin(r)]), wob=0.003, n=8)), 0.006, 0.002, 0.6, 0.2)
        # --- late: the lips' fine lines, more forehead, the jowl, a crepe of fine creases, the neck
        for u in np.linspace(0.05, 0.32, 6) + rng.normal(0, 0.012, 6):
            top = VM + rng.uniform(0.1, 0.2); late.stroke(S(wavy(rng, (u, VM + 0.045), (u + j(0.015), top), wob=0.002, n=6)), 0.0045, 0.0025, rng.uniform(0.35, 0.6), 0.15)
        for u in np.linspace(0.08, 0.26, 4) + rng.normal(0, 0.012, 4):
            late.stroke(S(wavy(rng, (u, VM - 0.2), (u + j(0.01), VM - rng.uniform(0.26, 0.3)), wob=0.001, n=6)), 0.004, 0.002, 0.3, 0.12)
        if side > 0:
            pts = wavy(rng, (-0.55, 1.17), (0.55, 1.18), bulge=-0.03, wob=0.012, n=30)
            for piece in broken(rng, pts, 2):
                late.stroke(piece, 0.01, 0.005, 0.5, 0.5)
        late.stroke(S(wavy(rng, (0.6, VM - 0.35), (0.82, VC - 0.05), bulge=-0.03, wob=0.004, n=14)), 0.014, 0.006, 0.6, 0.3)
        for v in (-1.95, -2.1):
            late.stroke(S(wavy(rng, (0.0, v + j(0.015)), (0.6, v + 0.06), bulge=-0.03, wob=0.006, n=18)), 0.012, 0.006, 0.5, 0.3)
        for _ in range(14):                                              # the crepe: cheeks, under the eyes, temples
            zone = rng.choice([1, 2], p=[0.6, 0.4])
            if zone == 0:
                c = np.array([rng.uniform(0.45, 0.95), rng.uniform(-0.95, -0.3)])
            elif zone == 1:
                c = np.array([rng.uniform(0.3, 0.75), rng.uniform(-0.3, -0.17)])
            else:
                c = np.array([rng.uniform(0.9, 1.15), rng.uniform(-0.1, 0.45)])
            ang = rng.normal(-1.25 if zone == 0 else -0.2, 0.25); L = rng.uniform(0.05, 0.1)
            late.stroke(S(wavy(rng, c, c + L * np.array([np.cos(ang), np.sin(ang)]), wob=0.001, n=6)), 0.004, 0.002, rng.uniform(0.15, 0.3), 0.08)
        # --- the shade: hollows under the eyes, the temples, beside the smile line, the jowls, the mouth's corners
        for (cu, cv_, ru, rv, k) in ((0.48, -0.24, 0.2, 0.075, 0.9), (1.05, 0.35, 0.16, 0.3, 0.65), (0.39, VN - 0.25, 0.07, 0.22, 0.55),
                                     (0.74, VC + 0.14, 0.18, 0.16, 0.6), (0.47, VM - 0.08, 0.05, 0.06, 0.5), (0.7, -0.75, 0.15, 0.2, 0.3)):
            cv2.ellipse(shade, (int(px(side * cu, cv_)[0]), int(px(side * cu, cv_)[1])), (int(ru / FS), int(rv / FS)), 0, 0, 360, k, -1)
        for t in np.linspace(0, 1, 12):                                 # beside the smile line: its fold's shadow
            uu = 0.3 + 0.2 * t + 0.035 * np.sin(np.pi * t); vv = VN - 0.04 - (VM - 0.12 - VN + 0.04) * -t
            cv2.circle(shade, (int(px(side * (uu + 0.03), vv)[0]), int(px(side * (uu + 0.03), vv)[1])), int(0.035 / FS), 0.45, -1)
    shade = cv2.GaussianBlur(shade, (0, 0), 0.05 / FS)
    return np.clip(np.dstack([early.done(), mid.done(), late.done(), shade]), 0, 1)   # r, g, b, a


def make(path):
    a = age()
    rgba = np.clip(a * 255, 0, 255).astype(np.uint8)
    cv2.imwrite(str(path), rgba[..., [2, 1, 0, 3]])                     # BGRA on disk


if __name__ == '__main__':
    import sys
    make(sys.argv[1])
