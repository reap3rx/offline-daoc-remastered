"""The HD hair styles made ready for the game: physics locks (authored, so the client guesses nothing), per-vertex
lock data, the slider morphs (length, volume), and the arrays a glTF mesh needs.

Per vertex, UV2 = (lock code, arc): lock code = lock * 16 + column (-1: held by the head), arc = how far along its
lock from where it leaves the scalp (skeleton units = inches). COLOR = (ao, ao, ao, tint): tint 0 for the band's
leather (not coloured by the hair colour). TANGENT = along the strand."""
import numpy as np
import hairgen as hg
import styles as st

STYLES = [  # key, builder, label, after
    ('crop', st.crop, 'Cropped Knot'),
    ('shoulder', st.shoulder, 'Shoulder Length'),
    ('ponytail', st.ponytail, 'High Ponytail'),
    ('braid', st.braid_style, 'Long Braid'),
    ('long', st.long_loose, 'Long and Loose'),
]
MIN_HANG = 1.6            # inches: loose hair hanging less than this past where it leaves the scalp stays with the head
COL_IN = 5.5              # inches across a lock between columns (hair_sim COL_M 0.14 m)
SECTOR = 34.0             # degrees round the neck: one lock of loose hair


def build(head, fn, length=1.0, volume=1.0):
    hg.RNG = np.random.default_rng(7)
    return fn(head, length=length, volume=volume)


def locks(hr):
    """Chains -> locks. Returns (per chain: lock index or -1, per chain: column), and the locks' meta."""
    h = hr.head
    nch = len(hr.chains)
    lock_of = -np.ones(nch, int); col_of = np.zeros(nch)
    meta = []
    if getattr(hr, 'hand', None) is not None:
        # hand-made (owner's Blender curves): each moving curve its own lock
        for i, c in enumerate(hr.chains):
            lock_of[i] = len(meta)
            light = c['kind'] == 'short'
            meta.append(dict(cols=1, tied=False, short=light, kind=c['kind'], mass=float(c.get('mass', 1.0))))
        return lock_of, col_of, meta
    # tied: a tail, a braid - one lock each
    for i, c in enumerate(hr.chains):
        if c['kind'] in ('tail', 'braid'):
            lock_of[i] = len(meta)
            meta.append(dict(cols=1, tied=True, short=False, kind=c['kind'], mass=float(np.clip(c.get('mass', 2.0), 1.5, 3.5))))
    # the rest that moves - loose hair and light pieces - in sections: k-means on where each leaves the head, its middle
    # and its tip (so a section is one compact piece of hair), the sides never sharing one across the face
    mv = []
    for i, c in enumerate(hr.chains):
        if c['kind'] not in ('loose', 'short'):
            continue
        X = c['points']
        seg = np.r_[0, np.cumsum(np.linalg.norm(X[1:] - X[:-1], axis=1))]
        if seg[-1] - c['leave'] < MIN_HANG:
            continue
        fp = X[seg >= c['leave']]
        if len(fp) < 2:
            fp = X[-2:]
        mv.append((i, np.r_[fp[0], fp[len(fp) // 2], fp[-1]], seg[-1] - c['leave'], c.get('width', 1.0)))
    if mv:
        F = np.array([m[1] for m in mv])
        hangs = np.array([m[2] for m in mv]); wid = np.array([m[3] for m in mv])
        K = int(np.clip(round(len(mv) / 2.5), 2, 6)) if getattr(hr, 'clump_mode', False) else int(np.clip(round(np.sum(hangs) / 45.0), 3, 9))
        K = min(K, len(mv))
        rng = np.random.default_rng(1)
        cen = F[rng.choice(len(F), K, replace=False)]
        for _ in range(30):
            lab = np.argmin(((F[:, None] - cen[None]) ** 2).sum(2), 1)
            for k in range(K):
                if (lab == k).any():
                    cen[k] = F[lab == k].mean(0)
        groups = []
        for k in range(K):
            g = np.where(lab == k)[0]
            if not len(g):
                continue
            tips = F[g, 6:9]
            front = tips[:, 1].mean() < h.c[1] + 0.5
            if front and (tips[:, 0] > 0.3).any() and (tips[:, 0] < -0.3).any():
                groups.append(g[tips[:, 0] >= 0]); groups.append(g[tips[:, 0] < 0])
            else:
                groups.append(g)
        for g in groups:
            if not len(g):
                continue
            ids = [mv[j][0] for j in g]
            hg_ = hangs[g]
            light = hg_.mean() < 4.0 or np.mean([hr.chains[i]['kind'] == 'short' for i in ids]) > 0.5
            area = float(np.sum(hg_ * wid[g]))
            tips = F[g, 6:9]
            r = np.mean(np.linalg.norm(tips[:, :2] - h.c[:2], axis=1))
            angs = np.arctan2(tips[:, 0], tips[:, 1] - h.c[1])
            span = (angs.max() - angs.min()) * r
            nc = 1 if light else int(np.clip(span // COL_IN + 1, 1, 2))
            li = len(meta)
            meta.append(dict(cols=nc, tied=False, short=bool(light), kind='short' if light else 'loose',
                             mass=float(np.clip(area / 12.0, 0.3, 0.8) if light else np.clip(area / 30.0, 0.6, 2.0))))
            for j, i in zip(g, ids):
                lock_of[i] = li
                col_of[i] = 0.0 if nc == 1 else (angs[list(g).index(j)] - angs.min()) / max(angs.max() - angs.min(), 1e-6)
    return lock_of, col_of, meta


def arrays(hr):
    """The style as one mesh's arrays (figure space, inches)."""
    P = np.concatenate(hr.P); T = np.concatenate(hr.T); UV = np.concatenate(hr.UV)
    TG = np.concatenate(hr.TG); VC = np.concatenate(hr.VC); NM = np.concatenate(hr.NM)
    VCH = np.concatenate(hr.VCH); VARC = np.concatenate(hr.VARC); VT = np.concatenate(hr.VTINT)
    lock_of, col_of, meta = locks(hr)
    code = -np.ones(len(P)); arc = np.zeros(len(P))
    for i, c in enumerate(hr.chains):
        m = VCH == i
        if not m.any() or lock_of[i] < 0:
            continue
        a = VARC[m] - (min(c['leave'], 0.4) if c['kind'] == 'short' and not c.get('hand') else c['leave'])
        held = a < 0
        cc = np.where(held, -1.0, lock_of[i] * 16 + col_of[i])
        code[m] = cc
        arc[m] = np.maximum(a, 0.0)
    # normals: unit, pointing out; a degenerate one from the head's middle
    bad = np.linalg.norm(NM, axis=1) < 1e-6
    NM[bad] = P[bad] - hr.head.c
    NM /= np.maximum(np.linalg.norm(NM, axis=1, keepdims=True), 1e-9)
    TG /= np.maximum(np.linalg.norm(TG, axis=1, keepdims=True), 1e-9)
    COL = np.c_[np.clip(VC, 0, 1), VT]
    return dict(P=P, T=T, UV=UV, UV2=np.c_[code, arc], N=NM, TAN=np.c_[TG, np.ones(len(P))], COLOR=COL), meta


# the traced styles (owner 2026-12-15: "as close as possible to their original shape"): key, label, the race's own
# style it is traced from (figure.json label), how its hair gathers
TRACED = [
    ('crop', 'Cropped Knot', 'Medium 3', {}, ['cel_f']),
    ('ponytail', 'High Ponytail', 'Medium 6', dict(gathered=True, pin_front=True, side_braid=True), ['cel_f']),
    ('shoulder', 'Shoulder Length', 'Long 5', {}, ['cel_f']),
    ('braid', 'French Braid', 'Long 9', dict(gathered='braid'), ['elf_f']),
    ('long', 'Long and Loose', 'Long 11', {}, ['elf_f']),
]


def traced_data(head, key, old, hints):
    import oldfit
    hr = oldfit.build(head, old['P'], old['T'], old['UV'], key, sep=0.35, under=False, clumps=True, **hints)
    A, meta = arrays(hr)
    morphs = {k: np.concatenate(v) for k, v in hr.MORPH.items()}
    for k, v in morphs.items():
        if v.shape != A['P'].shape:
            raise RuntimeError(f'{key} {k}: {v.shape} != {A["P"].shape}')
    return A, meta, morphs


def style_data(head, key, fn):
    base = build(head, fn)
    A, meta = arrays(base)
    morphs = {}
    for name, kw in (('hf_len', dict(length=1.45)), ('hf_len_s', dict(length=0.72)),
                     ('hf_volume', dict(volume=1.7)), ('hf_volume_s', dict(volume=0.45))):
        v = build(head, fn, **kw)
        Pv = np.concatenate(v.P)
        if Pv.shape != A['P'].shape:
            raise RuntimeError(f'{key} {name}: {Pv.shape} != {A["P"].shape} (topology changed)')
        morphs[name] = Pv - A['P']
    return A, meta, morphs


# hand-made styles (owner 2026-12-16, built in Blender; curves_out.py -> json): key, label, json, races
HAND = [
    ('long1', 'Shoulder Length', 'hand/cel_long1_fj.json', ['cel_f'], dict(fj_down=True)),  # (his 6s and 5s one less)
    ('med1', 'Medium Length', 'hand/cel_med1.json', ['cel_f'], dict(vary=True)),   # (owner: all one texture by mistake)
    ('long1', 'Long and Loose', 'hand/elf_long1.json', ['elf_f'], dict(root_high=True)),   # (the owner's, 2026-12-17)
]


def hand_data(head, key, path, opts=None):
    import handmade
    hr = handmade.build(head, path, key, **(opts or {}))
    A, meta = arrays(hr)
    morphs = {k: np.concatenate(v) for k, v in hr.MORPH.items()}
    for k, v in morphs.items():
        if v.shape != A['P'].shape:
            raise RuntimeError(f'{key} {k}: {v.shape} != {A["P"].shape}')
    return A, meta, morphs, hr
