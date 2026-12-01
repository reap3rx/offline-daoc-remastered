"""The story quests' dialogue pass (claude 2026-12-01): chain names, journal recaps and story fixes, one file per zone
in story_pass/ (CHAINS = {first quest: name}, RECAPS = {quest: text | {ending: text}}, FIX = [(old, new)],
REQUIRES = {quest: quest it follows}, NPCS = [{'copy': npc, 'id': new id, ...fields, 'drop': [fields]}] for a new
person made from an existing one, GIVERS = {quest: (old npc, new npc)} to hand a quest - its giver and its steps that
talk to that npc - to someone else).  Applied over the generated JSON, so it survives a regeneration:

    python story_pass.py <storyquests/quests folder> [--check]

It is idempotent: a FIX already applied (old gone, new there) is skipped.  Anything that doesn't fit - an unknown
quest or ending, a FIX found nowhere - stops it with an error and nothing is written."""
import glob
import json
import os
import runpy
import sys

HERE = os.path.dirname(os.path.abspath(__file__))


def strings(o, fn):
    if isinstance(o, dict):
        return {k: strings(v, fn) for k, v in o.items()}
    if isinstance(o, list):
        return [strings(v, fn) for v in o]
    if isinstance(o, str):
        return fn(o)
    return o


def count(o, s):
    n = [0]
    strings(o, lambda t: (n.__setitem__(0, n[0] + t.count(s)), t)[1])
    return n[0]


def apply(path, p):
    d = json.load(open(path, encoding='utf-8'))
    errs, notes = [], []
    for old, new in p.get('FIX', []):
        if count(d, old) and not (old in new and count(d, new)):
            d = strings(d, lambda t, o=old, n=new: t.replace(o, n))
            notes.append('fix: %s...' % old[:40])
        elif not count(d, new):
            errs.append('FIX not found: %r' % old[:60])
    qs = d['quests']
    byid = {q['id']: q for q in qs}
    npcs = {n['id']: n for n in d.get('npcs', [])}
    for spec in p.get('NPCS', []):
        spec = dict(spec)
        src, nid, drop = spec.pop('copy'), spec['id'], spec.pop('drop', [])
        if src not in npcs:
            errs.append('NPCS: no npc %s' % src); continue
        n = {k: v for k, v in npcs[src].items() if k not in drop}
        n.update(spec)
        if nid in npcs:
            d['npcs'][d['npcs'].index(npcs[nid])] = n
        else:
            d['npcs'].append(n)
        npcs[nid] = n
    for qid, (old, new) in p.get('GIVERS', {}).items():
        q = byid.get(qid)
        if not q or new not in npcs:
            errs.append('GIVERS: %s -> %s' % (qid, new)); continue
        if q['giver'] not in (old, new):
            errs.append('GIVERS: %s is given by %s' % (qid, q['giver'])); continue
        q['giver'] = new
        for st in q['steps']:
            if st.get('npc') == old:
                st['npc'] = new
    for qid, req in p.get('REQUIRES', {}).items():
        if qid not in byid or req not in byid:
            errs.append('REQUIRES: %s -> %s' % (qid, req))
        else:
            byid[qid]['requires'] = req
    for qid, name in p.get('CHAINS', {}).items():
        if qid not in byid:
            errs.append('CHAINS: no quest %s' % qid)
        elif byid[qid].get('requires'):
            errs.append('CHAINS: %s is not a first quest' % qid)
        else:
            byid[qid]['chain'] = name
    for qid, r in p.get('RECAPS', {}).items():
        q = byid.get(qid)
        if not q:
            errs.append('RECAPS: no quest %s' % qid)
            continue
        ends = q.get('endings', {})
        if isinstance(r, dict):
            if set(r) != set(ends):
                errs.append('RECAPS %s: endings %s, recaps for %s' % (qid, sorted(ends), sorted(r)))
                continue
            for k, t in r.items():
                ends[k]['recap'] = t
        else:
            q['recap'] = r
    missing = [q['id'] for q in qs if not q.get('recap') and not all(e.get('recap') for e in q.get('endings', {}).values())]
    return d, errs, notes, missing


def main():
    folder = sys.argv[1]
    check = '--check' in sys.argv
    out = {}
    bad = False
    for f in sorted(glob.glob(os.path.join(HERE, 'story_pass', '*.py'))):
        name = os.path.splitext(os.path.basename(f))[0]
        path = os.path.join(folder, name + '.json')
        if not os.path.exists(path):
            print('%s: no %s' % (name, path)); bad = True; continue
        p = runpy.run_path(f)
        d, errs, notes, missing = apply(path, p)
        print('%-24s %2d chains %3d recaps %2d fixes%s' % (name, len(p.get('CHAINS', {})), len(p.get('RECAPS', {})),
              len(notes), ('  NO RECAP: ' + ', '.join(missing)) if missing else ''))
        for e in errs:
            print('   ERROR ' + e)
        bad |= bool(errs)
        head = open(path, 'rb').read(4096)
        second = head.split(b'\n')[1] if b'\n' in head else b'  '
        out[path] = (d, b'\r\n' in head, (len(second) - len(second.lstrip(b' '))) or 2)
    if bad:
        sys.exit('stopped: nothing written')
    if not check:
        for path, (d, crlf, ind) in out.items():
            with open(path, 'w', encoding='utf-8', newline='\r\n' if crlf else '\n') as fh:
                json.dump(d, fh, ensure_ascii=False, indent=ind)
                fh.write('\n')
        print('wrote %d files' % len(out))


if __name__ == '__main__':
    main()
