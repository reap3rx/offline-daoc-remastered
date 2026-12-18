"""How alike are the human heads' scalps? For each pair of races (one sex): the scalp's points on the one head (above
the brows) taken to the same texture place on the other (HeadMap), the two lined up (moved, not scaled); the gap that is
left, mm: rms, 95th percentile, max - and where the worst gap is (front / top / back / sides).
  python compare.py <races dir>"""
import sys, pathlib, numpy as np, itertools
from build_hd_hair import Gltf
from headmap import HeadMap
R = pathlib.Path(sys.argv[1])
races = ['cel', 'sar', 'hig', 'nor', 'bri', 'ava']
def z(r):
    h = Gltf(R / r / 'figure.gltf').geo('head__hd')
    return {'head__hd__P': h['P'], 'head__hd__T': h['T'], 'head__hd__UV': h['UV']}
for sex in ('f', 'm'):
    Z = {r: z(f'{r}_{sex}') for r in races}
    print(f'--- {sex}: scalp gap after lining up (mm: rms / 95% / max, worst place)')
    for a, b in itertools.combinations(races, 2):
        Pa = Z[a]['head__hd__P']
        lim = np.percentile(Pa[:, 2], 62)
        S = Pa[Pa[:, 2] > lim]
        T = HeadMap(Z[a], Z[b])(S)
        T = T - (T.mean(0) - S.mean(0))
        d = np.linalg.norm(T - S, axis=1) * 25.4
        i = np.argmax(d); c = S.mean(0); v = S[i] - c
        where = 'top' if v[2] > 0.6 * np.linalg.norm(v) else ('front' if v[1] < -0.5 * np.linalg.norm(v) else ('back' if v[1] > 0.5 * np.linalg.norm(v) else 'side'))
        sc = np.linalg.norm(T - T.mean(0), axis=1).mean() / np.linalg.norm(S - S.mean(0), axis=1).mean()
        print(f'{a}-{b}: {np.sqrt((d**2).mean()):5.1f} / {np.percentile(d,95):5.1f} / {d.max():5.1f}  worst {where:5}  size x{sc:.3f}')
