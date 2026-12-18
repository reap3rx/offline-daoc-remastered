"""The first HD hair styles, built on any race's HD head."""
import numpy as np
import hairgen as hg
from hairgen import Hair, poisson_roots, smoothstep


def chin_z(h):
    return h.z['head__hd__P'][:, 2].min() + 0.0  # filled properly in landmarks()


def landmarks(h):
    P = h.P
    front = P[(np.abs(P[:, 0]) < 0.4)]
    # chin: lowest point of the face front (y well forward) above the neck
    f = front[front[:, 1] < h.eye_y + 1.2]
    h.chin = f[np.argmin(f[:, 2])] if len(f) else np.array([0, h.eye_y, h.eye_top - 4])
    h.top = P[np.argmax(P[:, 2])]
    B = h.B
    h.shoulder_z = np.percentile(B[np.abs(B[:, 0]) > 4.5][:, 2], 90)
    return h


def part_comb(h, part, crown=(180, 62), down_w=0.55, sweep=None):
    """Hair leaves its root away from the part line (a list of az/el points), then down.
    sweep: optional (az, el, strength) - an extra push of the front hair toward one side."""
    part = np.asarray(part, float)
    ts = np.linspace(0, 1, 30)
    pts = []
    for i in range(len(part) - 1):
        for t in ts:
            pts.append(part[i] * (1 - t) + part[i + 1] * t)
    PD = h.dirv(np.array(pts)[:, 0], np.array(pts)[:, 1])

    def comb(az, el):
        p = h.dirv(az, el)
        dots = p @ PD.T
        q = PD[np.argmax(dots, 1)]
        away = p - q
        dist = np.linalg.norm(away, axis=1, keepdims=True)
        down = np.array([0, 0, -1.0]) + 0 * p
        away = away / np.maximum(dist, 1e-6)
        w = np.exp(-dist / 0.5)
        d = away * w + down * (1 - w) * down_w + away * (1 - w) * (1 - down_w)
        if sweep is not None:
            sp = h.dirv(sweep[0], sweep[1])
            d += sweep[2] * (sp[None] - p) * smoothstep(0.0, 0.6, 1 - np.linalg.norm(p - h.dirv(0, 30), axis=1))[:, None]
        return d
    return comb


def render_tex():
    import hairtex
    return hairtex.strands(), hairtex.cap()


# ----------------------------------------------------------------------------- styles
def part_roots(h, part, step=3.5, off=3.0, rng=None):
    """Roots both sides of a part line (az/el points), every `step` degrees along it."""
    rng = rng or np.random.default_rng(4)
    part = np.asarray(part, float)
    out = []
    seglen = [np.degrees(np.arccos(np.clip(h.dirv(*part[i]) @ h.dirv(*part[i + 1]), -1, 1))) for i in range(len(part) - 1)]
    for i, L in enumerate(seglen):
        n = max(int(L / step), 1)
        for t in np.linspace(0, 1, n, endpoint=False):
            a, e = part[i] * (1 - t) + part[i + 1] * t
            for sgn in (-1, 1):
                # sideways from the part: along the azimuth on top, the off distance in degrees of arc
                da = sgn * off / max(np.cos(np.radians(e)), 0.25)
                out.append((a + da + rng.normal(0, 0.6), e + rng.normal(0, 0.6)))
    return np.array(out)


def ring_roots(h, centre, radius, n, jitter=1.0, rng=None):
    rng = rng or np.random.default_rng(6)
    a0, e0 = centre
    out = []
    for t in np.linspace(0, 2 * np.pi, n, endpoint=False):
        out.append((a0 + radius * np.cos(t) / max(np.cos(np.radians(e0)), 0.3) + rng.normal(0, jitter),
                    e0 + radius * np.sin(t) + rng.normal(0, jitter)))
    return np.array(out)


def line_roots(h, az_list, above=2.0, **line):
    az = np.asarray(az_list, float)
    return np.c_[az, h.hairline(az, **line) + above]


def shoulder(h, side=1, length=1.0, volume=1.0):
    """Shoulder-length, loose and straight, side parting (after celt Long 5)."""
    landmarks(h)
    h.face_guard = True
    hr = Hair(h, 'shoulder')
    hr.cap()
    pa = 18 * side
    part = [(pa, h.hairline(pa) + 1), (pa * 0.8, 50), (pa * 0.5, 72), (180, 72)]
    comb = part_comb(h, part[:3])
    tipz = h.chin_z - 2.6 - (length - 1) * 4
    cut = lambda az, el: tipz + 0.5 * smoothstep(60, 150, np.abs(az))
    def L_for(roots):
        rz = h.scalp(roots[:, 0], roots[:, 1])[:, 2]
        return (rz - tipz) * 1.25 + 2.5
    # 1) the fill underneath: even roots, darker
    fill = poisson_roots(h, (-180, 180), (-70, 80), 13, rng=np.random.default_rng(10))
    hr.loose(fill, L_for(fill), comb, lift=0, width=1.1, layer=0, cut_z=cut, shade=0.97, ridge=0.04)
    # 2) the perimeter: along the hairline, so the edge reads as hair growing from the skin
    ring = line_roots(h, np.r_[np.arange(-176, 180, 7.0)], above=1.5)
    hr.loose(ring, L_for(ring), comb, lift=2, width=0.7, layer=0.6, cut_z=cut, shade=0.9)
    # 3) the top sheet: from the part and the crown, long and wide, lying over everything else
    top = np.r_[part_roots(h, part[:3], step=2.2, off=2.5), part_roots(h, part[2:], step=2.8, off=2.5),
               part_roots(h, part[:3], step=3.0, off=9.0, rng=np.random.default_rng(8)), part_roots(h, part[2:], step=3.5, off=10.0, rng=np.random.default_rng(9)),
               part_roots(h, part[:3], step=4.0, off=17.0, rng=np.random.default_rng(12)), part_roots(h, part[2:], step=4.5, off=18.0, rng=np.random.default_rng(13))]
    hr.loose(top, L_for(top), comb, lift=2 + 2 * volume, width=1.25, layer=1.6 * volume, cut_z=cut, shade=1.0)
    return hr


def _L(h, roots, tipz, extra=2.5):
    rz = h.scalp(roots[:, 0], roots[:, 1])[:, 2]
    return np.maximum((rz - tipz) * 1.25 + extra, 1.5)


def crop(h, side=1, length=1.0, volume=1.0):
    """Short: jaw-length at the front, shorter at the nape, a small crown knot (after celt Medium 3)."""
    landmarks(h)
    h.face_guard = True
    hr = Hair(h, 'crop')
    hr.cap()
    pa = 8 * side
    part = [(pa, h.hairline(pa) + 1), (pa * 0.7, 50), (0, 70)]
    comb = part_comb(h, part)
    jaw = h.chin_z + 0.6 - (length - 1) * 3
    nape = h.ear_bot - 0.9 - (length - 1) * 3 if hasattr(h, 'ear_bot') else jaw + 1.5
    cut = lambda az, el: jaw + (nape - jaw) * smoothstep(70, 150, np.abs(az))
    tipz = min(jaw, nape)
    # knot at the crown: the hair round it is gathered into a small twist
    knot = (180, 52)
    near_knot = lambda az, el: np.degrees(np.arccos(np.clip(h.dirv(az, el) @ h.dirv(*knot), -1, 1))) < 16
    fill = poisson_roots(h, (-180, 180), (-70, 80), 13, rng=np.random.default_rng(10))
    hr.loose(fill, _L(h, fill, tipz), comb, lift=0, width=1.0, layer=0, cut_z=cut, shade=0.97, ridge=0.04)
    ring = line_roots(h, np.arange(-176, 180, 7.0), above=1.5)
    hr.loose(ring, _L(h, ring, tipz), comb, lift=2, width=0.65, layer=0.6, cut_z=cut, cut_jit=0.5)
    top = np.r_[part_roots(h, part, step=2.4, off=2.5), part_roots(h, part, step=3.0, off=9.0, rng=np.random.default_rng(8)),
                part_roots(h, part, step=4.0, off=16.0, rng=np.random.default_rng(12))]
    hr.loose(top, _L(h, top, tipz), comb, lift=3 + 2 * volume, width=1.15, layer=1.6 * volume, cut_z=cut, cut_jit=0.6)
    # the knot: short hair from round it combed in, then a small twisted tuft
    kr = ring_roots(h, knot, 9, 12)
    hr.comb_to(kr, knot, layer=2.2, k=6, width=0.8)
    X, base, nrm = hg.tail(hr, knot, 2.4, radius=0.38, n=16, width=0.7, lift=70, out=0.45, spread=1.6, grav=0.015, stiff=0.45,
                           kind='short')
    hg.band(hr, base - nrm * 0.12, nrm, radius=0.33, width=0.28, chain=len(hr.chains) - 1)
    return hr


def ponytail(h, side=1, length=1.0, volume=1.0):
    """High ponytail with a band, a side-swept fringe and two loose locks at the temples (after celt Medium 6)."""
    landmarks(h)
    h.face_guard = True
    hr = Hair(h, 'ponytail')
    hr.cap()
    tie = (180, 30)
    # everything above the hairline (bar the fringe) is combed back to the tie
    fringe_zone = lambda az, el: (np.abs(az - 12 * side) < 32) & (el < h.hairline(az) + 16)
    back = poisson_roots(h, (-180, 180), (-70, 88), 7.5, rng=np.random.default_rng(21),
                         extra_test=lambda a, e: not fringe_zone(a, e))
    hr.comb_to(back, tie, layer=0, k=10, width=0.8)
    hl = line_roots(h, np.arange(-176, 180, 6.0), above=1.0)
    hl = hl[~np.array([fringe_zone(a, e) for a, e in hl])]
    hr.comb_to(hl, tie, layer=0.6, k=10, width=0.6, shade=0.95)
    top = poisson_roots(h, (-180, 180), (-30, 88), 11, rng=np.random.default_rng(22),
                        extra_test=lambda a, e: not fringe_zone(a, e))
    hr.comb_to(top, tie, layer=1.3 * volume, k=10, width=1.1, shade=1.0)
    # the tail
    X, base, nrm = hg.tail(hr, tie, 9.5 * length, radius=0.62, n=56, width=1.1, lift=30, out=0.55, wave=0.35,
                           spread=1.0, stiff=0.3, bulge=1.6)
    hg.band(hr, base - nrm * 0.15, nrm, radius=0.42, width=0.42, chain=len(hr.chains) - 1)
    # the fringe: swept across the forehead to the far side, above the brow
    fr = poisson_roots(h, (12 * side - 30, 12 * side + 30), (-10, 70), 4.5, rng=np.random.default_rng(23),
                       extra_test=lambda a, e: fringe_zone(a, e))
    sweep = lambda az, el: np.c_[np.full(len(az), -side * 1.0), np.full(len(az), -0.25), np.full(len(az), -0.35)]
    hr.loose(fr, 4.2 * length + 0 * fr[:, 0], sweep, lift=6 * volume, width=0.75, layer=1.0, k=10, grav=0.035,
             stiff=0.35, cut_z=None, kind='short')
    # two loose locks in front of the ears
    lk = np.array([(h.ear_az - 24 if side > 0 else -(h.ear_az - 24), h.ear_el_top + 8), (-(h.ear_az - 24) if side > 0 else (h.ear_az - 24), h.ear_el_top + 8)])
    hr.loose(lk, np.array([5.0, 4.6]) * length, lambda a, e: np.tile([0, 0, -1.0], (len(a), 1)), lift=4, width=0.45,
             layer=1.0, k=10, wave=0.15, kind='short')
    return hr


def braid_style(h, side=1, length=1.0, volume=1.0):
    """Swept back off the face into one long plait from the back of the head, wisps at the temples (after elf Long 9)."""
    landmarks(h)
    h.face_guard = True
    hr = Hair(h, 'braid')
    hr.cap()
    tie = (180, 2)
    back = poisson_roots(h, (-180, 180), (-70, 88), 7.5, rng=np.random.default_rng(31))
    hr.comb_to(back, tie, layer=0, k=10, width=0.8)
    hl = line_roots(h, np.arange(-176, 180, 6.0), above=1.0)
    hr.comb_to(hl, tie, layer=0.6, k=10, width=0.6, shade=0.95)
    top = poisson_roots(h, (-180, 180), (-20, 88), 10, rng=np.random.default_rng(32))
    hr.comb_to(top, tie, layer=1.3 * volume, k=10, width=1.1)
    C = hg.braid(hr, tie, 14.0 * length, thick=0.85, crossings=9)
    lk = np.array([(h.ear_az - 30, h.ear_el_top + 14), (-(h.ear_az - 30), h.ear_el_top + 14)])
    hr.loose(lk, np.array([4.5, 4.0]) * length, lambda a, e: np.tile([0, -0.2, -1.0], (len(a), 1)), lift=5, width=0.4,
             layer=1.0, k=10, wave=0.12, kind='short')
    return hr


def long_loose(h, side=1, length=1.0, volume=1.0):
    """Long and straight to the middle of the back, centre parting, front locks over the chest (after elf Long 11)."""
    landmarks(h)
    h.face_guard = True
    hr = Hair(h, 'long')
    hr.cap()
    part = [(0, h.hairline(0) + 1), (0, 50), (0, 75), (180, 75)]
    comb0 = part_comb(h, part[:3])
    ea = abs(h.ear_az)

    def comb(az, el):
        d = comb0(az, el)
        # tuck behind the ears: hair rooted just in front of / above the ear goes back over it
        near = (np.abs(np.abs(az) - (ea - 15)) < 25) & (el < h.ear_el_top + 25)
        d[near] += np.array([0, 1.2, -0.4])
        # the front: off the face to the side and back
        fr = np.abs(az) < 45
        sgn = np.where(az >= 0, 1.0, -1.0)
        d[fr] += np.c_[sgn[fr] * 0.9, np.full(fr.sum(), 0.35), np.zeros(fr.sum())] * (1 - np.abs(az[fr]) / 45)[:, None]
        return d
    tipz = h.shoulder_z - 8.0 - (length - 1) * 6
    cut = lambda az, el: tipz + 1.2 * np.cos(np.radians(az)) ** 2 * (np.abs(az) < 90)
    fill = poisson_roots(h, (-180, 180), (-70, 80), 12, rng=np.random.default_rng(40))
    hr.loose(fill, _L(h, fill, tipz, 3.5), comb, lift=0, width=1.15, layer=0, cut_z=cut, shade=0.97, ridge=0.04, k=18)
    ring = line_roots(h, np.arange(-176, 180, 7.0), above=1.5)
    hr.loose(ring, _L(h, ring, tipz, 3.5), comb, lift=2, width=0.7, layer=0.6, cut_z=cut, k=18)
    top = np.r_[part_roots(h, part[:3], step=2.2, off=2.5), part_roots(h, part[2:], step=2.8, off=2.5),
                part_roots(h, part[:3], step=3.0, off=9.0, rng=np.random.default_rng(8)), part_roots(h, part[2:], step=3.5, off=10.0, rng=np.random.default_rng(9)),
                part_roots(h, part[:3], step=4.0, off=17.0, rng=np.random.default_rng(12)), part_roots(h, part[2:], step=4.5, off=18.0, rng=np.random.default_rng(13)),
                part_roots(h, part[:3], step=4.5, off=26.0, rng=np.random.default_rng(14)), part_roots(h, part[2:], step=5.0, off=27.0, rng=np.random.default_rng(15))]
    hr.loose(top, _L(h, top, tipz, 3.5), comb, lift=2 + 2 * volume, width=1.3, layer=1.6 * volume, cut_z=cut, k=18)
    # front locks: from just behind the temples, falling forward of the shoulders over the chest
    fl = np.array([(a * s, h.ear_el_top + e) for s in (1, -1) for a, e in ((ea - 32, 18), (ea - 26, 8), (ea - 38, 26))])
    fwd = lambda az, el: np.c_[np.sign(az) * 0.3, np.full(len(az), -1.0), np.full(len(az), -0.6)]
    hr.loose(fl, _L(h, fl, tipz + 2.0, 3.0), fwd, lift=4, width=0.85, layer=1.2, cut_z=lambda a, e: tipz + 2.0 + 0 * a, k=18)
    return hr
