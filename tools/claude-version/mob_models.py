"""Monsters of the story quests and the zone events that came out wearing the wrong thing (claude 2026-12-02, owner:
"The glimmer lights in the Order of the Azure quest in Lough Gur were not glimmer mobs, but celts"): their NPC templates
carry a model the client draws as something else (the glimmerling's 2144 is a Hibernian peasant, the glimmer ardent's
too), or no template at all (a plain figure). Each gets the model the same monster wears in the world.

    python mob_models.py <storyquests/quests folder> <dynamicevents/zones folder> [--check]

Idempotent: a monster that already names a model keeps it."""
import glob, json, os, sys

# (template, the name it must have or None for any, model)
MODELS = [
    (60161430, 'bog light', 966),          # glimmerling template: a bog's light is a will-o'-the-wisp (Wisp)
    (60161430, None, 2332),                # glimmerling / glimmer light: the light the world's glimmerlings are
    (60161402, None, 618),                 # glimmer ardent: the revamped glimmer caster, as in the world
    (60159273, 'anger sprite', 633),       # cluricaun-trip template as an anger sprite: the evil pixie
    (60158249, None, 1885),                # bainshee: the classic bainshee, not a shopkeeper
    (5232525, None, 18),                   # ruthless brigand (no such template): the Briton bandit leader
    (12967, None, 28),                     # Accolon of Gaul (no such template): an armoured knight
    (60164357, None, 866),                 # nacken: 33634 isn't in the client - the sea elf
]


def walk(o, hits):
    if isinstance(o, dict):
        t = o.get('template')
        if isinstance(t, int) and 'model' not in o:
            for tid, name, model in MODELS:
                if t == tid and (name is None or str(o.get('name', '')).lower() == name):
                    o['model'] = model
                    hits.append((t, o.get('name'), model))
                    break
        for v in o.values():
            walk(v, hits)
    elif isinstance(o, list):
        for v in o:
            walk(v, hits)


def main():
    check = '--check' in sys.argv
    total = 0
    for folder in [a for a in sys.argv[1:] if not a.startswith('--')]:
        for f in sorted(glob.glob(os.path.join(folder, '*.json'))):
            raw = open(f, 'rb').read()
            d = json.loads(raw.decode('utf-8-sig'))
            hits = []
            walk(d, hits)
            if not hits:
                continue
            total += len(hits)
            print('%-28s %s' % (os.path.basename(f), ', '.join(sorted({'%s->%d' % (h[1], h[2]) for h in hits}))))
            if check:
                continue
            crlf = b'\r\n' in raw[:4096]
            second = raw.split(b'\n')[1] if b'\n' in raw else b'  '
            ind = (len(second) - len(second.lstrip(b' '))) or None
            if second.startswith(b'\t'):
                ind = '\t'
            with open(f, 'w', encoding='utf-8', newline='\r\n' if crlf else '\n') as fh:
                json.dump(d, fh, ensure_ascii=False, indent=ind)
                fh.write('\n')
    print(total, 'monsters', '(check only)' if check else 'given their models')


main()
