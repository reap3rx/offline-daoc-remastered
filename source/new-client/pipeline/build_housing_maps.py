"""The housing regions' maps (owner 2026-11-30: "Housing/graveyard zone needs maps"): each zone's drawn-from-above
picture (tests/map_render.gd) as its map, the house lots marked on it, the housing entrance and - on a Hardcore world -
the graveyards named; a region map of the zones side by side; their maps.json entries."""
import json, sys, cv2, numpy as np
from PIL import Image, ImageDraw, ImageFont
R = sys.argv[1]            # folder of z###_render_1024.jpg
OUT = sys.argv[2]
houses = json.load(open(sys.argv[3]))
ZONES = {  # zone: (region, name, OffsetY, OffsetX)
 13: (2, 'Caerwent', 64, 64), 16: (2, 'Old Sarum', 72, 64), 17: (2, 'Rilan', 56, 64), 18: (2, 'Dalton', 64, 56),
 20: (2, 'Brisworthy', 56, 56), 64: (2, 'Aylesbury', 72, 56), 260: (2, 'Chiltern', 64, 48), 261: (2, 'Sherborne', 72, 48),
 262: (2, 'Stoneleigh', 56, 48),
 114: (102, 'Erikstaad', 64, 64), 117: (102, 'Arothi', 56, 64), 118: (102, 'Carlingford', 64, 72), 119: (102, 'Wyndham', 72, 64),
 121: (102, 'Frisia', 72, 72), 122: (102, 'Kaupang', 56, 72), 266: (102, 'Holmestrand', 64, 80), 267: (102, 'Nittedal', 72, 80),
 268: (102, 'Stavgaard', 56, 80),
 213: (202, 'Meath', 64, 64), 215: (202, 'Dunshire', 64, 56), 217: (202, 'Torrylin', 72, 64), 218: (202, 'Kilcullen', 64, 72),
 219: (202, 'Saeranthal', 72, 56), 225: (202, 'Aberillan', 72, 72), 272: (202, 'Tullamore', 80, 64), 273: (202, 'Moycullen', 80, 56),
 274: (202, 'Broughshane', 80, 72)}
REGION_NAMES = {2: 'Albion Housing', 102: 'Midgard Housing', 202: 'Hibernia Housing'}
HUB = {2: (585071, 561548), 102: (526303, 561704), 202: (555552, 526123)}
GROUNDS = {261: 'Field of the Fallen', 267: 'Field of the Fallen', 273: 'Field of the Fallen',
           262: "Veterans' Ground", 268: "Veterans' Ground", 274: "Veterans' Ground"}
ZU = 8 * 8192
FONT = next((f for f in ('/usr/share/fonts/truetype/dejavu/DejaVuSerif-Bold.ttf', '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf') if __import__('os').path.exists(f)), None)
import os
if not os.path.exists(FONT):
    FONT = None


def font(sz):
    return ImageFont.truetype(FONT, sz) if FONT else ImageFont.load_default()


def zone_px(z, x, y, size):
    _, _, oy, ox = ZONES[z]
    return (x - ox * 8192) / ZU * size, (y - oy * 8192) / ZU * size


def label(draw, xy, text, sz, fill=(255, 232, 170, 255)):
    f = font(sz)
    l, t, r, b = draw.textbbox((0, 0), text, font=f)
    x, y = xy[0] - (r - l) / 2, xy[1] - (b - t) / 2
    for dx in (-2, -1, 0, 1, 2):
        for dy in (-2, -1, 0, 1, 2):
            draw.text((x + dx, y + dy), text, font=f, fill=(20, 14, 8, 230))
    draw.text((x, y), text, font=f, fill=fill)
    return [int(x - 3), int(y - 3), int(r - l + 6), int(b - t + 8)]


os.makedirs(OUT + '/original', exist_ok=True); os.makedirs(OUT + '/render', exist_ok=True)
entries = {}
gate = {}
lots_in = {z: [] for z in ZONES}
for reg, num, x, y, zz, hd, model, owner in houses:
    for z, (r, nm, oy, ox) in ZONES.items():
        if r == reg and ox * 8192 <= x < ox * 8192 + ZU and oy * 8192 <= y < oy * 8192 + ZU:
            lots_in[z].append((x, y, hd, bool(owner)))
for z, (reg, nm, oy, ox) in ZONES.items():
    img = Image.open(f'{R}/z{z:03d}_render_1024.jpg').convert('RGB')
    S = 1024
    # the painted map: the picture, a touch warmer and darker at the edges like the client's maps, the lots on it
    a = np.asarray(img).astype(np.float32) / 255
    yy, xx = np.mgrid[0:S, 0:S] / S - 0.5
    vig = 1 - 0.35 * np.clip((np.hypot(xx, yy) - 0.35) / 0.4, 0, 1)
    a = a * vig[..., None] * np.array([1.04, 1.0, 0.92])
    img = Image.fromarray(np.clip(a * 255, 0, 255).astype(np.uint8))
    d = ImageDraw.Draw(img, 'RGBA')
    for (x, y, hd, owned) in lots_in[z]:
        px, py = zone_px(z, x, y, S)
        s = 5
        d.rectangle([px - s, py - s, px + s, py + s], fill=(214, 190, 140, 200) if not owned else (190, 120, 60, 230), outline=(60, 40, 20, 230))
    hx, hy = HUB[reg]
    if z in GROUNDS and lots_in[z]:
        g = min(lots_in[z], key=lambda l: (l[0] - hx) ** 2 + (l[1] - hy) ** 2)
        gate[z] = (g[0], g[1])
        px, py = zone_px(z, g[0], g[1], S)
        d.line([px - 10, py, px + 10, py], fill=(235, 235, 245, 255), width=4)
        d.line([px, py - 14, px, py + 12], fill=(235, 235, 245, 255), width=4)
        d.line([px - 10, py, px + 10, py], fill=(30, 30, 40, 255), width=1)
        d.line([px, py - 14, px, py + 12], fill=(30, 30, 40, 255), width=1)
    if ox * 8192 <= hx < ox * 8192 + ZU and oy * 8192 <= hy < oy * 8192 + ZU:
        px, py = zone_px(z, hx, hy, S)
        d.ellipse([px - 9, py - 9, px + 9, py + 9], fill=(255, 215, 90, 255), outline=(40, 25, 10, 255), width=2)
    img.save(f'{OUT}/original/z{z:03d}.png')
    # the names over the drawn picture when zoomed in (the map draws them at one size): the entrance, the graveyard
    lab = Image.new('RGBA', (1024, 1024), (0, 0, 0, 0)); ld = ImageDraw.Draw(lab)
    boxes = []
    if ox * 8192 <= hx < ox * 8192 + ZU and oy * 8192 <= hy < oy * 8192 + ZU:
        px, py = zone_px(z, hx, hy, 1024)
        boxes.append(label(ld, (px, py - 30), 'Housing Entrance', 22))
    if z in GROUNDS:
        gx, gy = zone_px(z, *gate[z], 1024)
        gx = min(max(gx, 200), 824); gy = min(max(gy, 60), 960)
        boxes.append(label(ld, (gx, gy - 46), GROUNDS[z], 34, fill=(225, 225, 235, 255)))
        boxes.append(label(ld, (gx, gy - 8), '(Hardcore worlds)', 20, fill=(200, 200, 210, 255)))
    if boxes:
        lab.save(f'{OUT}/render/z{z:03d}_labels.png')
        json.dump({'size': 1024, 'boxes': boxes}, open(f'{OUT}/render/z{z:03d}_labels.json', 'w'))
    desc = 'The housing lands of %s. Lots: %d.' % (REGION_NAMES[reg].split()[0], len(lots_in[z]))
    if z in GROUNDS:
        desc += ' On a Hardcore world the realm buries its fallen here: the %s.' % GROUNDS[z]
    entries[str(z)] = {'name': nm, 'map': f'z{z:03d}.png', 'areas': [], 'region_map': reg, 'desc': desc, 'region': reg, 'type': 0}
# region maps: the zones side by side, each square named
regions = {}
for reg in (2, 102, 202):
    zs = [z for z in ZONES if ZONES[z][0] == reg]
    xs = sorted({ZONES[z][3] for z in zs}); ys = sorted({ZONES[z][2] for z in zs})
    n = max(len(xs), len(ys)); cell = 256 // n
    W = 512; c2 = W // n
    canvas = Image.new('RGB', (W, W), (24, 20, 16))
    ox0 = (n - len(xs)) * c2 // 2; oy0 = (n - len(ys)) * c2 // 2
    zl = []
    for z in zs:
        i = xs.index(ZONES[z][3]); j = ys.index(ZONES[z][2])
        tile = Image.open(f'{OUT}/original/z{z:03d}.png').resize((c2, c2), Image.LANCZOS)
        canvas.paste(tile, (ox0 + i * c2, oy0 + j * c2))
        zl.append({'zone': z, 'left': round((ox0 + i * c2) / 2), 'top': round((oy0 + j * c2) / 2), 'width': c2 // 2, 'height': c2 // 2})
    dd = ImageDraw.Draw(canvas, 'RGBA')
    for q in zl:
        x, y, w = q['left'] * 2, q['top'] * 2, q['width'] * 2
        dd.rectangle([x, y, x + w - 1, y + w - 1], outline=(200, 170, 100, 200), width=2)
        label(dd, (x + w / 2, y + w / 2), ZONES[q['zone']][1], 18)
    canvas.save(f'{OUT}/original/r{reg:03d}.png')
    regions[str(reg)] = {'name': REGION_NAMES[reg], 'map': f'r{reg:03d}.png', 'desc': '', 'zones': zl}
json.dump({'zones': entries, 'regions': regions}, open(f'{OUT}/housing_maps.json', 'w'), indent=1)
print('done', len(entries), {k: len(v) for k, v in lots_in.items()})
