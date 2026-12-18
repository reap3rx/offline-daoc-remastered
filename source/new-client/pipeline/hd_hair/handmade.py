"""Hair made by hand in Blender (owner 2026-12-16: curves with a bevel profile, a base layer over the scalp, built in
layers from the nape up) made ready for the game. curves_out.py writes each curve's finished mesh, its middle line, its
control points (its joints) and its free_joints; this turns them into the style's arrays and physics:
  - a curve in a "Basehair" collection: held (it never moves)
  - free_joints set on a curve: that many joints from its tip move; the rest of it is held
  - not set: a piece at the front (bangs) moves at its last two joints; any other from where it leaves the head
  - each moving curve its own lock; its weight by how much hair is in it (thickness x length); no clump pushes
    another (they slide through each other)"""
import json
import re
import numpy as np
from hairgen import Hair, smoothstep, ATLAS
import hairgen as hg

FRONT_FREE = 2
# (owner 2026-12-16: "fitting it for helmets") where each helm type's rim runs round the head, per race: the elevation
# (degrees) at azimuths -180, -160 .. 160, from how far the classic styles' own helm morphs (figure.json helm_hair)
# draw the hair in - above the rim it is under the helm. Type 1 (circlets) leaves the hair as it is.
HELM_RIMS = {"cel_f": {2: [-8.3, -6.1, -1.7, 0.2, -0.3, 0.8, 3.7, 8.3, 14.3, 17.8, 14.8, 7.8, 2.9, 0.5, -0.3, 1.0, -0.4, -5.7],
                       3: [-58.9, -58.3, -55.9, -47.4, -28.1, -7.6, 2.6, 8.0, 14.3, 17.8, 14.8, 7.6, 2.1, -7.7, -28.1, -47.4, -55.7, -58.0]},
             "elf_f": {2: [-17.5, -18.4, -19.6, -19.0, -16.8, -9.3, 4.2, 12.3, 14.8, 16.3, 14.8, 11.8, 3.9, -9.4, -17.7, -19.6, -19.6, -18.4],
                       3: [-18.1, -18.6, -19.6, -19.0, -16.8, -9.4, 3.9, 12.0, 14.6, 16.2, 14.5, 11.3, 3.7, -9.4, -17.7, -19.6, -19.6, -18.7]}}


def helm_rim(race, t, az):
    r = HELM_RIMS.get(race, HELM_RIMS['cel_f'])[t]
    a = np.arange(-180, 180, 20.0)
    return np.interp(np.asarray(az, float), np.r_[a, 180.0], np.r_[r, r[0]])
LEAVE_IN = 0.45


def _arcs(C):
    return np.r_[0, np.cumsum(np.linalg.norm(C[1:] - C[:-1], axis=1))]


def _along(C, s, sq):
    out = np.stack([np.interp(sq, s, C[:, c]) for c in range(3)], 1)
    over = sq > s[-1]
    if over.any():
        t = C[-1] - C[-2]; t /= max(np.linalg.norm(t), 1e-9)
        d = t * 0.8 + np.array([0, 0, -0.2]); d /= np.linalg.norm(d)
        out[over] = C[-1] + d * (sq[over] - s[-1])[:, None]
    return out


def build(head, path, name='hand', vary=False, fj_down=False, root_high=False):
    d = json.load(open(path)) if isinstance(path, str) else path
    hg.RNG = np.random.default_rng(7)
    rng = np.random.default_rng(3)
    hr = Hair(head, name)
    hr.MORPH = {'hf_len': [], 'hf_len_s': [], 'hf_volume': [], 'hf_volume_s': [], 'hf_helm2': [], 'hf_helm3': []}
    race = d.get('race', 'cel_f')
    hr.clump_mode = True
    hr.hand = []
    vols = []
    for cv in d['curves']:
        V = np.array(cv['verts'], float); C = np.array(cv['centre'], float)
        vols.append(np.mean(np.linalg.norm(V - C.mean(0), axis=1)) ** 2 * _arcs(C)[-1])
    vref = float(np.median(vols)) if vols else 1.0
    for ci, cv in enumerate(d['curves']):
        V = np.array(cv['verts'], float); T = np.array(cv['tris'], int)
        N = np.array(cv['normals'], float); C = np.array(cv['centre'], float)
        CP = np.array(cv['ctrl'], float)
        # (owner 2026-12-17: the strands on one side "take shine/discoloring much more" - the curves mirrored in
        # Blender came out wound the other way round, so the game saw their outsides as back faces and lit them inside
        # out: each strand's triangles wound to agree with its own (outward) normals)
        g = np.cross(V[T[:, 1]] - V[T[:, 0]], V[T[:, 2]] - V[T[:, 0]])
        if np.mean(np.sum(g * (N[T[:, 0]] + N[T[:, 1]] + N[T[:, 2]]), 1) > 0) < 0.5:
            T = T[:, [0, 2, 1]]
        UVb = np.array(cv['uv'], float) if cv.get('uv') else np.zeros((len(V), 2))
        # root: the end on the head (nearer its surface); the line runs root -> tip. root_high (a style's option, owner
        # 2026-12-17: the elf Long and Loose's strands hang past the neck and shoulders, their tips came nearer the
        # figure than their roots and moved from the wrong end - "on this hair style alone all of the tips will be
        # lower than the strand's roots"): a strand falling more than 3" from end to end is rooted at its upper end.
        # (Not for every style: the Celt Medium's swept-back strands rise from their roots to the tie.)
        dh, ih = head.kd.query(C[[0, -1]])
        up = 0 if C[0, 2] >= C[-1, 2] else 1
        if root_high and abs(C[0, 2] - C[-1, 2]) > 3.0:
            first_is_root = up == 0
        else:
            first_is_root = dh[0] <= dh[1]
        if not first_is_root:
            C = C[::-1]; CP = CP[::-1]
        s = _arcs(C); L = s[-1]
        # each vertex: its place along the line
        dd = np.linalg.norm(V[:, None] - C[None], axis=2)
        j = np.argmin(dd, 1)
        varc = s[j]
        # the texture: v along the clump, u round it (the Blender uv's own axes, whichever runs along)
        cu = np.corrcoef(UVb[:, 0], varc)[0, 1] if UVb[:, 0].std() > 1e-6 else 0
        cv_ = np.corrcoef(UVb[:, 1], varc)[0, 1] if UVb[:, 1].std() > 1e-6 else 0
        around = UVb[:, 1] if abs(cu) > abs(cv_) else UVb[:, 0]
        around = (around - around.min()) / max(np.ptp(around), 1e-6)
        col = int(rng.integers(4))
        # (owner: each strand's material names its texture - hand/tex in name order: 01 Balanced, 02 HighContrast,
        # 03 TipSheen, 04 BroadClumps)
        mat = re.sub(r'[^a-z0-9]', '', (cv.get('material') or '').lower())
        for k, key in enumerate(('balanced', 'highcontrast', 'tipsheen', 'broadclumps')):
            if key in mat and not vary:
                col = k                                  # (vary: the owner's "vary them in game" - a texture each at random)
        UV = np.c_[(col + 0.02 + 0.96 * around) / ATLAS, varc / max(L, 1e-6)]
        # where it is free from
        held = cv['collection'].lower().startswith('basehair')
        fj = cv.get('free_joints')
        cps = np.array([s[np.argmin(np.linalg.norm(C - p, axis=1))] for p in CP])
        front = C[0, 1] < head.c[1] - 1.8
        if held:
            free_from = None
        elif fj is not None:
            fj = int(fj)
            if fj_down and fj >= 5:
                fj -= 1          # (owner 2026-12-16: "reduce the free_joints that I had set to 6 and 5 down one")
            free_from = None if fj <= 0 else (cps[max(len(cps) - 1 - fj, 0)] if fj < len(cps) else 0.0)
        elif front:
            free_from = cps[max(len(cps) - 1 - FRONT_FREE, 0)]
        else:
            dc = head.kd.query(C)[0]
            az, el = head.angles(C)
            off = np.where((dc > 1.1) | ((el < head.hairline(az) - 3.0) & (dc > 0.15)))[0]
            free_from = s[off[0]] if len(off) else None
        # shade: the side facing the head darker, the root a little darker
        inward = np.sum(N * (head.c - V), 1) / np.maximum(np.linalg.norm(head.c - V, axis=1), 1e-9)
        ao = (0.95 - 0.25 * np.clip(inward, 0, 1)) * (0.82 + 0.18 * smoothstep(0, 0.3, varc / max(L, 1e-6)))
        VC = np.repeat(ao[:, None], 3, 1)
        TG = np.gradient(C, axis=0)[j]
        if free_from is None or L - free_from < 0.5:
            cid = -1; arcs = None
            light = False
        else:
            nfree = int(np.sum(cps > free_from + 1e-6))
            light = nfree <= 3 or (L - free_from) < 3.0      # a bang: keeps its shape, sways at the tip
            vol = vols[ci] / vref
            cid = hr.new_chain(C, 'short' if light else 'loose', float(free_from), width=float(np.sqrt(vols[ci] / max(L, 1e-6))),
                               volume=float(vols[ci]), mass=float(np.clip(vol, 0.3, 0.8) if light else np.clip(vol, 0.6, 2.0)),
                               hand=True)
            arcs = varc
        hr.add_mesh(V, T, UV, TG, VC, N, cid, varc if cid >= 0 else None)
        hr.hand.append(dict(name=cv['name'], held=cid < 0, free_from=free_from, len=L, light=light))
        # the creator's morphs: the line moved (longer / shorter past where it is free; fuller / flatter), the clump with it
        ff = free_from if free_from is not None else L
        hang = np.maximum(s - ff, 0); fr = hang > 0
        Cl = _along(C, s, np.where(fr, ff + hang * 1.4, s))
        Cs = _along(C, s, np.where(fr, ff + hang * 0.7, s))
        out = C - np.c_[np.full(len(C), head.c[0]), np.full(len(C), head.c[1]), np.minimum(C[:, 2], head.c[2])]
        out /= np.maximum(np.linalg.norm(out, axis=1, keepdims=True), 1e-9)
        vk = 0.4 * smoothstep(0, 2.5, s)[:, None] * (0.3 if held else 1.0)
        Cv = C + out * vk
        # (flatter, owner 2026-12-16: "lowering the volume bugs the hair ... how it bends" - pushed into the head and back
        # out point by point, the line kinked: now each point in only as far as it has room over the head, smoothed
        # along the strand, so the strand keeps its bend)
        room = np.maximum(head.kd.query(C)[0] - 0.25, 0.0) * 0.6
        amt = np.minimum(vk[:, 0] * 0.8, room)
        amt = np.convolve(np.pad(amt, 2, mode='edge'), np.ones(5) / 5, mode='valid')
        amt = np.minimum(amt, room)
        Cf = C - out * amt[:, None]
        # under a helm: the strand drawn in under the scalp where the helm covers it (hidden there, as the classic
        # styles' own helm morphs do), easing back out just below the rim, where it comes out from under the helm
        az, el = head.angles(C)
        rs = np.linalg.norm(head.scalp(az, el) - head.c, axis=1)
        Cin = head.c + (C - head.c) / np.maximum(np.linalg.norm(C - head.c, axis=1, keepdims=True), 1e-9) * (rs - 0.6)[:, None]
        helms = []
        for t in (2, 3):
            w = smoothstep(helm_rim(race, t, az) - 3.0, helm_rim(race, t, az) + 4.0, el)
            w = np.convolve(np.pad(w, 2, mode='edge'), np.ones(5) / 5, mode='valid')
            helms.append(C + (Cin - C) * w[:, None])
        for key, Cm in (('hf_len', Cl), ('hf_len_s', Cs), ('hf_volume', Cv), ('hf_volume_s', Cf),
                        ('hf_helm2', helms[0]), ('hf_helm3', helms[1])):
            hr.MORPH[key].append((Cm - C)[j])
    return hr
