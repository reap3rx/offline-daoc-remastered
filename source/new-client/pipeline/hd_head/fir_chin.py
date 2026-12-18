"""The Firbolg man's classic head: where the landmarks put the chin, and the midline's profile below the mouth.
  python fir_chin.py <race folder> (run in pipeline/hd_head)"""
import sys, numpy as np
ARG = sys.argv[1]
from headio import load_head, G, bones
from landmarks import race_landmarks, NAMES
h = load_head(G(ARG))
g = G(ARG)
B, names = bones(g)
L, parts = race_landmarks(h, names)
P = h['P']
E = np.linalg.norm(L['eyeL'] - L['eyeR'])
mm = (L['mouthL'] + L['mouthR']) / 2
print('E %.3f  mouth %s  chin %s  (chin %.2f E below the mouth)' % (E, mm.round(2), L['chin'].round(2), (mm[2] - L['chin'][2]) / E))
mid = np.abs(P[:, 0]) < 0.12 * E
for k in np.arange(0.0, 2.6, 0.2):
    s = mid & (np.abs(P[:, 2] - (mm[2] - k * E)) < 0.1 * E)
    if s.any():
        i = np.argmin(P[s, 1])
        print('  %.1f E below mouth: most forward y %.2f (z %.2f)  n %d' % (k, P[s][i, 1], P[s][i, 2], s.sum()))
