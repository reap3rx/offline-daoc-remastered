"""The server's look identity table (claude 2026-12-02, owner: "two different tacuil vests that have the same appearance
will unlock because they have different names"): many item model numbers draw exactly the same thing in the client.
From the client's own tables - armor.json (each model's parts, mesh and texture, for each gender) and weapons.json (each
model's glTF) - every model that looks like a lower-numbered one is mapped to that one. The server's styles (one unlock
a look) and its loot (drops that really look different) read it: gameutils/data/look_keys.json.

    python make_look_keys.py <client content folder> <out json>"""
import json, os, sys
content, out = sys.argv[1], sys.argv[2]
armor = json.load(open(os.path.join(content, 'characters', 'armor.json'), encoding='utf-8'))['models']
weapons = json.load(open(os.path.join(content, 'weapons', 'weapons.json'), encoding='utf-8'))['models']


def armor_key(entry):
    parts = []
    robe = False
    for g in ('m', 'f'):
        for part, val in sorted((entry.get(g) or {}).items()):
            mesh, tex = (val + [None, None])[:2] if isinstance(val, list) else (None, val)
            tex = str(tex).lower()
            if part == 'body':
                robe = robe or tex.startswith('rob')
                mesh = None                      # (the item's extension picks the torso's mesh, not the table)
            parts.append('%s:%s:%s:%s' % (g, part, mesh, tex))
    return '|'.join(parts), robe


def canon(table, keyf):
    first, out, robes = {}, {}, []
    for k in sorted(table, key=lambda x: int(x)):
        key, robe = keyf(table[k])
        if not key:
            continue
        if robe:
            robes.append(int(k))
        if key in first:
            out[k] = first[key]
        else:
            first[key] = int(k)
    return out, robes, len(first)


a, robes, na = canon(armor, armor_key)
w, _, nw = canon(weapons, lambda e: ((e.get('file') or e.get('nif') or '').lower(), False))
json.dump({'armor': a, 'weapon': w, 'robes': robes}, open(out, 'w', encoding='utf-8', newline='\n'), indent=0, sort_keys=True)
print('armor: %d models, %d looks (%d alike); weapons: %d models, %d looks (%d alike); robes %d' %
      (len(armor), na, len(a), len(weapons), nw, len(w), len(robes)))
