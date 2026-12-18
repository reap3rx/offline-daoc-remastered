"""Carry a head rebuild into the installed figure without losing what came after it (claude 2026-12-17, the Firbolg
man's chin). The installed figure.gltf is head2.py's output plus later steps (the body sliders' morph targets); a fresh
head2 build has the head and the head-carried morphs only. So: build twice from the same source - as it was
(baseline) and with the fix (fixed) - and copy into the installed figure only the data the fix changed, each piece
matched by mesh, attribute or morph-target name, and only where the installed data still equals the baseline's.
  python transplant.py <installed figure.gltf> <baseline figure.gltf> <fixed figure.gltf> <out figure.gltf>"""
import sys, json, base64
import numpy as np
sys.path.insert(0, '../hd_hair')
from build_hd_hair import Gltf

DT = {5126: np.float32, 5123: np.uint16, 5125: np.uint32, 5121: np.uint8, 5122: np.int16, 5120: np.int8}


def keys(g):
    out = {}
    for m in g.g['meshes']:
        names = m.get('extras', {}).get('targetNames', [])
        for pi, p in enumerate(m['primitives']):
            for a, i in p['attributes'].items():
                out[(m.get('name'), pi, 'attr', a)] = i
            if 'indices' in p:
                out[(m.get('name'), pi, 'idx', '')] = p['indices']
            for ti, t in enumerate(p.get('targets', [])):
                tn = names[ti] if ti < len(names) else '#%d' % ti
                for a, i in t.items():
                    out[(m.get('name'), pi, 'tgt:' + tn, a)] = i
    return out


def put(g, key, arr, like):
    """A new dense accessor in g holding arr (the type of accessor `like`), set in place of the old at key."""
    a0 = g.g['accessors'][like]
    dt = DT[a0['componentType']]
    if a0['type'] == 'SCALAR':
        arr = arr.reshape(-1)
    data = np.ascontiguousarray(arr.astype(dt)).tobytes()
    g.g['buffers'].append({'byteLength': len(data), 'uri': 'data:application/octet-stream;base64,' + base64.b64encode(data).decode()})
    g.g['bufferViews'].append({'buffer': len(g.g['buffers']) - 1, 'byteOffset': 0, 'byteLength': len(data)})
    a = {'bufferView': len(g.g['bufferViews']) - 1, 'componentType': a0['componentType'], 'count': len(arr), 'type': a0['type']}
    if 'min' in a0 and key[2] == 'attr':
        a['min'] = arr.reshape(len(arr), -1).min(0).tolist(); a['max'] = arr.reshape(len(arr), -1).max(0).tolist()
    elif 'min' in a0:
        a['min'] = arr.reshape(len(arr), -1).min(0).tolist(); a['max'] = arr.reshape(len(arr), -1).max(0).tolist()
    g.g['accessors'].append(a)
    ni = len(g.g['accessors']) - 1
    mesh = next(m for m in g.g['meshes'] if m.get('name') == key[0])
    p = mesh['primitives'][key[1]]
    if key[2] == 'attr':
        p['attributes'][key[3]] = ni
    elif key[2] == 'idx':
        p['indices'] = ni
    else:
        names = mesh.get('extras', {}).get('targetNames', [])
        ti = names.index(key[2][4:]) if key[2][4:] in names else int(key[2][5:])
        p['targets'][ti][key[3]] = ni


inst, base, fix = Gltf(sys.argv[1]), Gltf(sys.argv[2]), Gltf(sys.argv[3])
ki, kb, kf = keys(inst), keys(base), keys(fix)
changed = skipped = same = 0
by_mesh = {}
for k, fi in kf.items():
    if k not in kb:
        continue
    fa, ba = fix.acc(fi), base.acc(kb[k])
    if fa.shape == ba.shape and np.allclose(fa, ba, atol=1e-6):
        same += 1
        continue
    if k not in ki:
        print('  not in the installed figure:', k); skipped += 1; continue
    ia = inst.acc(ki[k])
    if ia.shape != ba.shape or not np.allclose(ia, ba, atol=1e-4):
        print('  the installed data differs from the baseline - left as it is:', k); skipped += 1; continue
    put(inst, k, fa, ki[k])
    changed += 1
    by_mesh[k[0]] = by_mesh.get(k[0], 0) + 1
print('changed %d, unchanged %d, skipped %d' % (changed, same, skipped))
for m, n in sorted(by_mesh.items(), key=lambda x: -x[1])[:25]:
    print('  %-40s %d' % (m, n))
# the buffers back as they were read (the Gltf reader decoded them), the new ones as written
g = inst.g
for i, b in enumerate(g['buffers']):
    if 'uri' not in b or not b['uri'].startswith('data:'):
        pass
open(sys.argv[4], 'w', encoding='utf-8').write(json.dumps(g, separators=(',', ':')))
print('wrote', sys.argv[4])
