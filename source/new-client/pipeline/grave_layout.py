"""The Hardcore graveyards' ground plan (owner 2026-12-01): for each graveyard zone, a memorial plaza where the
neighbourhood's marketplace stood, and around it a grid of burial sections filling the zone's flat ground outward.

A section is a 24 x 20 m block; blocks sit on one grid anchored at the plaza (28 m apart east-west, 24 m north-south,
so 4 m walks run between them) and are listed nearest the plaza first, ring by ring. A section takes its kind when it
is first used: gravestones and monuments (8 x 5 places, 3 x 4 m) or tombs and mausoleums (6 x 4 places, 4 x 5 m, a
mausoleum the 2 x 2 places from an even corner). Both kinds' places are listed here, in the order they fill (the row
nearest the plaza first, then outward: a timeline), each with its ground height; a place on a slope, in or by water,
under a tree or against any of the zone's fixtures is left out (the next place is used).

Graves face the walk on the plaza's side of their section. Output (server/data/graveyard_layout.json):
  {zone: {"region", "plaza": [x, y, z, heading] | null, "plaza_radius", "clear": [[x, y, r]...],
          "sections": [{"c": [x, y], "h": heading, "z": base z, "a": places, "b": places, "m": mausoleum bits}]}}
in the server's region units (40 to the metre). A section's places are worked out from its centre and heading
(Graveyard.cs PlacePos, the same arithmetic as section_places); "a" / "b" carry each place's height as base64 int16
offsets from "z" (-32768: no grave there), "m" a bit per "b" place where a mausoleum's 2 x 2 block may start.
"""
import base64, json, math, sys
from pathlib import Path
import numpy as np

U = 40.0                                   # server units per metre
SEC_W, SEC_D = 24.0, 20.0                  # a section (across x, along y)
PITCH_X, PITCH_Y = 28.0, 24.0
A_DX, A_DY = 3.0, 4.0
B_DX, B_DY = 4.0, 5.0
PLAZA_R = 30.0                             # the plaza (no graves; its fixtures are cleared)
PLAZA_KEEP = 1                             # blocks within this many grid steps of the plaza are the plaza's
EDGE = 45.0                                # metres kept clear of the zone's edge walls

TREES = ('pine', 'pintre', 'elm', 'oak', 'willow', 'birch', 'vrgrn', 'mushroom umbrella')
BIG = ('hut', 'tower', 'shop', 'armory', 'tavern', 'cottage', 'shack', 'stable', 'marketplace')
LONG = ('dock', 'bridge', 'ship', 'boat', 'raft')
MID = ('stall', 'cart', 'forge', 'blacksmith', 'haystack', 'well', 'armor', 'weapon', 'arch', 'fence', 'log', 'ring', 'board')


def fixture_radius(name, scale):
    n = name.lower()
    r = 2.5
    if any(k in n for k in TREES):
        r = 3.0
    elif any(k in n for k in BIG):
        r = 12.0
    elif any(k in n for k in LONG):
        r = 11.0
    elif any(k in n for k in MID):
        r = 4.5
    return r * max(1.0, float(scale or 1.0))


class Ground:
    def __init__(self, heights, water_ids, levels, fixtures):
        self.h = heights
        self.n = heights.shape[0]
        self.cell = 1638.4 / (self.n - 1)
        self.water = water_ids
        self.levels = levels
        f = [(p['pos'][0], p['pos'][2], fixture_radius(p['name'], p.get('scale'))) for p in fixtures]
        self.fx = np.array(f, np.float32).reshape(-1, 3)

    def height(self, x, y):
        gx, gy = np.clip(x / self.cell, 0, self.n - 1.001), np.clip(y / self.cell, 0, self.n - 1.001)
        i, j = int(gy), int(gx)
        ty, tx = gy - i, gx - j
        h = self.h
        return float((h[i, j] * (1 - tx) + h[i, j + 1] * tx) * (1 - ty) + (h[i + 1, j] * (1 - tx) + h[i + 1, j + 1] * tx) * ty)

    def wet(self, x, y):
        wn = self.water.shape[0]
        i, j = min(int(y / 1638.4 * wn), wn - 1), min(int(x / 1638.4 * wn), wn - 1)
        wid = int(self.water[i, j])
        return wid in self.levels and self.height(x, y) < self.levels[wid] + 0.4

    def fits(self, x, y, w, d, max_rise):
        """A footprint w x d (metres) centred at x, y: inside the edges, level enough, dry, clear of fixtures."""
        if not (EDGE < x < 1638.4 - EDGE and EDGE < y < 1638.4 - EDGE):
            return None
        pts = [(x + ax * w / 2, y + ay * d / 2) for ax in (-1, 0, 1) for ay in (-1, 0, 1)]
        hs = [self.height(px, py) for px, py in pts]
        if max(hs) - min(hs) > max_rise:
            return None
        for px, py in pts + [(x + ax * (w / 2 + 1.5), y + ay * (d / 2 + 1.5)) for ax in (-1, 1) for ay in (-1, 1)]:
            if self.wet(px, py):
                return None
        if len(self.fx):
            dx = np.maximum(np.abs(self.fx[:, 0] - x) - w / 2, 0)
            dy = np.maximum(np.abs(self.fx[:, 1] - y) - d / 2, 0)
            if np.any(np.hypot(dx, dy) < self.fx[:, 2]):
                return None
        return sum(hs) / len(hs)


def heading_toward(dx, dy):
    """DAoC heading (0 faces +y / south, 1024 west, 2048 north, 3072 east) of the dominant axis toward dx, dy."""
    if abs(dx) > abs(dy):
        return 3072 if dx > 0 else 1024
    return 0 if dy > 0 else 2048


def section_places(g, cx, cy, face, dx, dy, w, d, rise):
    """The places of one section in filling order: the row nearest the walk it faces first. dx: spacing along a row,
    dy: between rows; w x d: a grave's footprint (across x along its facing)."""
    fx, fy = {0: (0, 1), 2048: (0, -1), 1024: (-1, 0), 3072: (1, 0)}[face]     # the way the graves face
    ax, ay = (1, 0) if fx == 0 else (0, 1)                                      # along a row
    across, back = (SEC_W, SEC_D) if fx == 0 else (SEC_D, SEC_W)
    cols, rows = int(across // dx), int(back // dy)
    fw, fd = (w, d) if fx == 0 else (d, w)                                       # the footprint in x, y
    out = []
    for r in range(rows):
        for c in range(cols):
            a = -(cols - 1) * dx / 2 + c * dx
            b = (rows - 1) * dy / 2 - r * dy                                     # row 0 nearest the faced walk
            x, y = cx + ax * a + fx * b, cy + ay * a + fy * b
            out.append((r, c, x, y, g.fits(x, y, fw, fd, rise)))
    return out, cols, rows


def plan(zone, heights, water_ids, levels, fixtures, plaza_xy, ox, oy, with_plaza=True):
    # the lots' signposts go with the houses (the client hides them on holy ground), the plaza's fixtures with the plaza
    g = Ground(heights, water_ids, levels, [f for f in fixtures if 'housesign' not in f['name'].lower()
                                            and not (with_plaza and math.hypot(f['pos'][0] - plaza_xy[0], f['pos'][2] - plaza_xy[1]) < PLAZA_R)])
    px, py = plaza_xy
    to_u = lambda x, y, z: [int(round(ox * 8192 + x * U)), int(round(oy * 8192 + y * U)), int(round(z * U))]
    blocks = []
    for i in range(-int(1638 / PITCH_X) - 1, int(1638 / PITCH_X) + 2):
        for j in range(-int(1638 / PITCH_Y) - 1, int(1638 / PITCH_Y) + 2):
            if abs(i) <= PLAZA_KEEP and abs(j) <= PLAZA_KEEP:
                continue
            cx, cy = px + i * PITCH_X, py + j * PITCH_Y
            if not (0 < cx < 1638.4 and 0 < cy < 1638.4):
                continue
            blocks.append((math.hypot(cx - px, cy - py), math.atan2(cy - py, cx - px), i, j, cx, cy))
    blocks.sort()
    sections = []
    for dist, ang, i, j, cx, cy in blocks:
        face = heading_toward(px - cx, py - cy)
        a, ac, ar = section_places(g, cx, cy, face, A_DX, A_DY, 1.8, 1.5, 0.6)
        b, bc, br = section_places(g, cx, cy, face, B_DX, B_DY, 2.0, 3.2, 0.7)
        if sum(1 for *_, z in a if z is not None) < 0.3 * len(a):
            continue
        bidx = {(r, c): (x, y, z) for r, c, x, y, z in b}
        mz = [z for *_, z in a if z is not None]
        base = int(round(sum(mz) / len(mz) * U))
        enc = lambda zs: base64.b64encode(np.array([-32768 if z is None else int(round(z * U)) - base for z in zs],
                                                   '<i2').tobytes()).decode()
        mbits = []
        for r, c, x, y, z in b:
            m = 0
            if z is not None and r % 2 == 0 and c % 2 == 0 and all(bidx.get((r + dr, c + dc), (0, 0, None))[2] is not None
                                                                   for dr in (0, 1) for dc in (0, 1)):
                mx = sum(bidx[(r + dr, c + dc)][0] for dr in (0, 1) for dc in (0, 1)) / 4
                my = sum(bidx[(r + dr, c + dc)][1] for dr in (0, 1) for dc in (0, 1)) / 4
                m = 1 if g.fits(mx, my, 9.0, 9.0, 0.9) is not None else 0
            mbits.append(m)
        cu = to_u(cx, cy, 0)[:2]
        sections.append({'c': cu, 'h': face, 'z': base, 'a': enc([z for *_, z in a]), 'b': enc([z for *_, z in b]),
                         'm': base64.b64encode(np.packbits(np.array(mbits, np.uint8), bitorder='little').tobytes()).decode()})
    pz = g.height(px, py)
    clear = [[*to_u(px, py, 0)[:2], int(PLAZA_R * U)]] if with_plaza else []
    return {'plaza': to_u(px, py, pz) + [0] if with_plaza else None, 'plaza_radius': int(PLAZA_R * U), 'clear': clear,
            'sections': sections}


def marketplace(fixtures):
    best = None
    for f in fixtures:
        if 'marketplace' in f['name'].lower():
            d = math.hypot(f['pos'][0] - 819.2, f['pos'][2] - 819.2)
            if best is None or d < best[0]:
                best = (d, f['pos'][0], f['pos'][2])
    return (best[1], best[2]) if best else (819.2, 819.2)


def place_xy(sec, kind, ox, oy):
    """The section's valid places' x, y in zone metres (for drawing; the server's PlacePos does the same)."""
    dx, dy = (A_DX, A_DY) if kind == 'a' else (B_DX, B_DY)
    fx, fy = {0: (0, 1), 2048: (0, -1), 1024: (-1, 0), 3072: (1, 0)}[sec['h']]
    ax, ay = (1, 0) if fx == 0 else (0, 1)
    across, back = (SEC_W, SEC_D) if fx == 0 else (SEC_D, SEC_W)
    cols, rows = int(across // dx), int(back // dy)
    zs = np.frombuffer(base64.b64decode(sec[kind]), '<i2')
    cx, cy = sec['c'][0] / U - ox * 8192 / U, sec['c'][1] / U - oy * 8192 / U
    out = []
    for i, z in enumerate(zs):
        if z == -32768:
            continue
        r, c = divmod(i, cols)
        a = -(cols - 1) * dx / 2 + c * dx
        b = (rows - 1) * dy / 2 - r * dy
        out.append((cx + ax * a + fx * b, cy + ay * a + fy * b))
    return out
