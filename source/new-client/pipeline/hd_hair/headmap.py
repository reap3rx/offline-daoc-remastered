"""One HD head to another (owner 2026-12-16: "adapt the base hair that I made for the other HD head shapes"): a point
near the first head -> the place on its surface nearest it (its texture coordinates) and how far out along the surface's
normal it sits -> the same texture place on the other head, the same distance out along its normal. The heads differ
in their meshes (the elf's ears), not in how their texture lays over them."""
import numpy as np
from scipy.spatial import cKDTree


def _samples(z, n=6):
    P = z['head__hd__P']; T = z['head__hd__T']; UV = z['head__hd__UV']
    # vertex normals
    fn = np.cross(P[T[:, 1]] - P[T[:, 0]], P[T[:, 2]] - P[T[:, 0]])
    vn = np.zeros_like(P)
    for j in range(3):
        np.add.at(vn, T[:, j], fn)
    vn /= np.maximum(np.linalg.norm(vn, axis=1, keepdims=True), 1e-9)
    bs = []
    for i in range(n + 1):
        for j in range(n + 1 - i):
            bs.append((i / n, j / n, 1 - (i + j) / n))
    bs = np.array(bs)
    S = np.einsum('bk,tkd->tbd', bs, P[T]).reshape(-1, 3)
    SU = np.einsum('bk,tkd->tbd', bs, UV[T]).reshape(-1, 2)
    SN = np.einsum('bk,tkd->tbd', bs, vn[T]).reshape(-1, 3)
    SN /= np.maximum(np.linalg.norm(SN, axis=1, keepdims=True), 1e-9)
    return S, SU, SN


class HeadMap:
    def __init__(self, za, zb):
        self.A, self.AU, self.AN = _samples(za)
        self.B, self.BU, self.BN = _samples(zb)
        self.ka = cKDTree(self.A)
        self.kb = cKDTree(self.BU)

    def __call__(self, X):
        X = np.atleast_2d(X)
        _, ia = self.ka.query(X)
        d = np.sum((X - self.A[ia]) * self.AN[ia], 1)
        _, ib = self.kb.query(self.AU[ia])
        return self.B[ib] + self.BN[ib] * d[:, None]
