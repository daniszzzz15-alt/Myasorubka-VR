"""Geometry helpers: SDF fields, tubes, shells, noise, Blender objects."""
import math
import numpy as np
import bpy, bmesh
from skimage import measure

# ------------------------------------------------------------------ noise
_rng = np.random.default_rng(7)
_P = np.tile(_rng.permutation(256), 3)
_G = _rng.normal(size=(256, 3))
_G /= np.linalg.norm(_G, axis=1)[:, None]


def perlin(x, y, z):
    x, y, z = np.broadcast_arrays(x, y, z)
    xi, yi, zi = np.floor(x).astype(np.int32), np.floor(y).astype(np.int32), np.floor(z).astype(np.int32)
    xf, yf, zf = (x - xi).astype(np.float32), (y - yi).astype(np.float32), (z - zi).astype(np.float32)
    xi &= 255; yi &= 255; zi &= 255
    fade = lambda t: t * t * t * (t * (t * 6 - 15) + 10)
    u, v, w = fade(xf), fade(yf), fade(zf)

    def grad(i, j, k, a, b, c):
        g = _G[_P[_P[_P[xi + i] + yi + j] + zi + k]]
        return (g[..., 0] * a + g[..., 1] * b + g[..., 2] * c).astype(np.float32)

    l = lambda a, b, t: a + (b - a) * t
    x1 = l(grad(0, 0, 0, xf, yf, zf), grad(1, 0, 0, xf - 1, yf, zf), u)
    x2 = l(grad(0, 1, 0, xf, yf - 1, zf), grad(1, 1, 0, xf - 1, yf - 1, zf), u)
    x3 = l(grad(0, 0, 1, xf, yf, zf - 1), grad(1, 0, 1, xf - 1, yf, zf - 1), u)
    x4 = l(grad(0, 1, 1, xf, yf - 1, zf - 1), grad(1, 1, 1, xf - 1, yf - 1, zf - 1), u)
    return l(l(x1, x2, v), l(x3, x4, v), w)


# ------------------------------------------------------------------ SDF primitives -> (fn, bbox)
def ell(c, r):
    c = np.array(c, np.float32); r = np.array(r, np.float32)

    def f(x, y, z):
        px, py, pz = x - c[0], y - c[1], z - c[2]
        k0 = np.sqrt((px / r[0]) ** 2 + (py / r[1]) ** 2 + (pz / r[2]) ** 2)
        k1 = np.sqrt((px / r[0] ** 2) ** 2 + (py / r[1] ** 2) ** 2 + (pz / r[2] ** 2) ** 2)
        return np.where(k1 > 1e-5, k0 * (k0 - 1) / np.maximum(k1, 1e-5), -r.min())
    return f, (c - r, c + r)


def cap(a, b, ra, rb=None):
    a = np.array(a, np.float32); b = np.array(b, np.float32)
    rb = ra if rb is None else rb
    ab = b - a
    L = float(ab @ ab) or 1e-9

    def f(x, y, z):
        px, py, pz = x - a[0], y - a[1], z - a[2]
        t = np.clip((px * ab[0] + py * ab[1] + pz * ab[2]) / L, 0, 1)
        d = np.sqrt((px - ab[0] * t) ** 2 + (py - ab[1] * t) ** 2 + (pz - ab[2] * t) ** 2)
        return d - (ra + (rb - ra) * t)
    m = max(ra, rb)
    return f, (np.minimum(a, b) - m, np.maximum(a, b) + m)


def grow(prim, by):
    f, (lo, hi) = prim
    return (lambda x, y, z: f(x, y, z) - by), (lo - by, hi + by)


def smin(a, b, k):
    if k <= 0:
        return np.minimum(a, b)
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0, 1)
    return b + (a - b) * h - k * h * (1 - h)


class Field:
    def __init__(self, lo, hi, res):
        self.lo = np.array(lo, np.float32); self.res = res
        n = np.ceil((np.array(hi) - self.lo) / res).astype(int) + 1
        xs, ys, zs = [(self.lo[i] + res * np.arange(n[i])).astype(np.float32) for i in range(3)]
        self.x, self.y, self.z = xs[:, None, None], ys[None, :, None], zs[None, None, :]
        self.d = np.full(n, 1.0, np.float32)

    def _slice(self, bb, m):
        lo = np.maximum(((bb[0] - m - self.lo) / self.res).astype(int), 0)
        hi = np.minimum(((bb[1] + m - self.lo) / self.res).astype(int) + 2, self.d.shape)
        return tuple(slice(lo[i], max(lo[i], hi[i])) for i in range(3))

    def _op(self, prim, k, sign):
        f, bb = prim
        s = self._slice(bb, k + 0.012)
        x, y, z = self.x[s[0]], self.y[:, s[1]], self.z[:, :, s[2]]
        v = np.broadcast_to(f(x, y, z), self.d[s].shape)
        if sign > 0:
            self.d[s] = smin(self.d[s], v, k)
        else:
            self.d[s] = -smin(-self.d[s], v, k)

    def add(self, prim, k=0.0):
        self._op(prim, k, 1); return self

    def sub(self, prim, k=0.0):
        self._op(prim, k, -1); return self

    def clip(self, g):
        """keep where g(x,y,z) < 0"""
        self.d = np.maximum(self.d, np.broadcast_to(g(self.x, self.y, self.z), self.d.shape)).astype(np.float32)
        return self

    def offset(self, g):
        self.d = (self.d + np.broadcast_to(g(self.x, self.y, self.z), self.d.shape)).astype(np.float32)
        return self

    def copy(self):
        o = object.__new__(Field)
        o.__dict__ = dict(self.__dict__); o.d = self.d.copy()
        return o

    def interior(self, n, depth, seed=0):
        idx = np.argwhere(self.d < -depth)
        if len(idx) == 0:
            return np.zeros((0, 3))
        r = np.random.default_rng(seed)
        pick = idx[r.choice(len(idx), min(n, len(idx)), replace=False)]
        return self.lo + pick * self.res

    def mesh(self, smooth=3):
        d = np.pad(self.d, 1, constant_values=1.0)
        v, f, _, _ = measure.marching_cubes(d, 0.0, spacing=(self.res,) * 3)
        v = v + self.lo - self.res
        a, b, c = v[f[:, 0]], v[f[:, 1]], v[f[:, 2]]
        if np.einsum("ij,ij->i", a - self.lo, np.cross(b - self.lo, c - self.lo)).sum() < 0:
            f = f[:, ::-1]
        if smooth:
            v = taubin(v, f, smooth)
        return v, f


def taubin(v, f, it):
    e = np.vstack([f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]]])
    e = np.vstack([e, e[:, ::-1]])
    n = len(v)
    deg = np.maximum(np.bincount(e[:, 0], minlength=n), 1)[:, None]
    for _ in range(it):
        for lam in (0.5, -0.53):
            s = np.stack([np.bincount(e[:, 0], weights=v[e[:, 1], i], minlength=n) for i in range(3)], 1)
            v = v + lam * (s / deg - v)
    return v


# ------------------------------------------------------------------ mesh builders
class Mesh:
    def __init__(self):
        self.v, self.f = [], []

    def add(self, v, f):
        n = len(self.v)
        self.v.extend([tuple(float(c) for c in p) for p in v])
        self.f.extend([tuple(int(i) + n for i in face) for face in f])
        return self

    def tube(self, pts, r, **kw):
        return self.add(*tube(pts, r, **kw))

    def ball(self, c, r, sub=2, rot=None):
        return self.add(*ball(c, r, sub, rot))


def spline(pts, step, radii):
    P = np.array(pts, float)
    R = np.full(len(P), radii, float) if np.isscalar(radii) else np.array(radii, float)
    if len(R) != len(P):
        R = np.interp(np.linspace(0, 1, len(P)), np.linspace(0, 1, len(R)), R)
    Q = np.vstack([2 * P[0] - P[1], P, 2 * P[-1] - P[-2]])
    out, rad = [], []
    for i in range(1, len(Q) - 2):
        p0, p1, p2, p3 = Q[i - 1], Q[i], Q[i + 1], Q[i + 2]
        t0 = 0.0
        t1 = t0 + max(np.linalg.norm(p1 - p0), 1e-6) ** 0.5
        t2 = t1 + max(np.linalg.norm(p2 - p1), 1e-6) ** 0.5
        t3 = t2 + max(np.linalg.norm(p3 - p2), 1e-6) ** 0.5
        n = max(2, int(math.ceil(np.linalg.norm(p2 - p1) / step)))
        for j in range(n):
            t = t1 + (t2 - t1) * j / n
            a1 = (t1 - t) / (t1 - t0) * p0 + (t - t0) / (t1 - t0) * p1
            a2 = (t2 - t) / (t2 - t1) * p1 + (t - t1) / (t2 - t1) * p2
            a3 = (t3 - t) / (t3 - t2) * p2 + (t - t2) / (t3 - t2) * p3
            b1 = (t2 - t) / (t2 - t0) * a1 + (t - t0) / (t2 - t0) * a2
            b2 = (t3 - t) / (t3 - t1) * a2 + (t - t1) / (t3 - t1) * a3
            out.append((t2 - t) / (t2 - t1) * b1 + (t - t1) / (t2 - t1) * b2)
            rad.append(R[i - 1] + (R[i] - R[i - 1]) * j / n)
    out.append(P[-1]); rad.append(R[-1])
    return np.array(out), np.array(rad)


def tube(pts, r, sides=8, step=0.008, flat=(1.0, 1.0), rfn=None, caps=True):
    p, rad = spline(pts, step, r)
    if rfn is not None:
        s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))])
        rad = rad * rfn(s)
    tang = np.gradient(p, axis=0)
    tang /= np.maximum(np.linalg.norm(tang, axis=1)[:, None], 1e-9)
    ref = np.array([1.0, 0, 0])
    if abs(tang[0] @ ref) > 0.9:
        ref = np.array([0, 0, 1.0])
    nrm = ref - tang[0] * (tang[0] @ ref)
    nrm /= np.linalg.norm(nrm)
    ang = np.linspace(0, 2 * math.pi, sides, endpoint=False)
    V, F = [], []
    for i in range(len(p)):
        nrm = nrm - tang[i] * (tang[i] @ nrm)
        nrm /= max(np.linalg.norm(nrm), 1e-9)
        bn = np.cross(tang[i], nrm)
        for a in ang:
            V.append(p[i] + rad[i] * (math.cos(a) * flat[0] * nrm + math.sin(a) * flat[1] * bn))
    for i in range(len(p) - 1):
        for j in range(sides):
            a, b = i * sides + j, i * sides + (j + 1) % sides
            F.append((a, b, b + sides, a + sides))
    if caps:
        c0, c1 = len(V), len(V) + 1
        V.append(p[0] - tang[0] * rad[0] * 0.5); V.append(p[-1] + tang[-1] * rad[-1] * 0.5)
        last = (len(p) - 1) * sides
        for j in range(sides):
            F.append((c0, (j + 1) % sides, j))
            F.append((c1, last + j, last + (j + 1) % sides))
    return V, F


_ico = {}


def ball(c, r, sub=2, rot=None):
    if sub not in _ico:
        bm = bmesh.new()
        bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=1.0)
        bm.verts.ensure_lookup_table()
        _ico[sub] = (np.array([v.co for v in bm.verts]), [[v.index for v in f.verts] for f in bm.faces])
        bm.free()
    v, f = _ico[sub]
    v = v * (np.array([r] * 3) if np.isscalar(r) else np.array(r))
    if rot is not None:
        from mathutils import Euler
        v = v @ np.array(Euler(rot).to_matrix()).T
    return v + np.array(c), f


def shell(grid, th):
    """grid: (nu, nv, 3) surface; returns a closed slab of thickness th."""
    g = np.array(grid, float)
    nu, nv, _ = g.shape
    n = np.cross(np.gradient(g, axis=0), np.gradient(g, axis=1))
    n /= np.maximum(np.linalg.norm(n, axis=2)[..., None], 1e-12)
    a, b = (g + n * th / 2).reshape(-1, 3), (g - n * th / 2).reshape(-1, 3)
    V = np.vstack([a, b]); N = nu * nv
    idx = lambda i, j: i * nv + j
    F = []
    for i in range(nu - 1):
        for j in range(nv - 1):
            q = (idx(i, j), idx(i + 1, j), idx(i + 1, j + 1), idx(i, j + 1))
            F.append(q)
            F.append(tuple(k + N for k in q[::-1]))
    border = [idx(i, 0) for i in range(nu)] + [idx(nu - 1, j) for j in range(1, nv)] + \
             [idx(i, nv - 1) for i in range(nu - 2, -1, -1)] + [idx(0, j) for j in range(nv - 2, 0, -1)]
    for k in range(len(border)):
        p, q = border[k], border[(k + 1) % len(border)]
        F.append((q, p, p + N, q + N))
    return V, F


def loft(curves, nu=24, nv=10):
    """curves: list of polylines; surface interpolated across them."""
    rows = []
    for c in curves:
        p, _ = spline(c, 0.002, 1.0)
        s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))])
        t = np.linspace(0, s[-1], nu)
        rows.append(np.stack([np.interp(t, s, p[:, i]) for i in range(3)], 1))
    rows = np.array(rows)  # (ncurves, nu, 3)
    out = []
    for i in range(nu):
        col = rows[:, i, :]
        p, _ = spline(col, 0.002, 1.0)
        s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))])
        t = np.linspace(0, s[-1], nv)
        out.append(np.stack([np.interp(t, s, p[:, k]) for k in range(3)], 1))
    return np.array(out)


# ------------------------------------------------------------------ Blender
MATS = {}
COLLS = {}


def srgb_lin(c):
    return ((c + 0.055) / 1.055) ** 2.4 if c > 0.04045 else c / 12.92


def material(name, hexcol, alpha=1.0, rough=0.42):
    m = bpy.data.materials.new(name)
    rgb = [srgb_lin(int(hexcol[i:i + 2], 16) / 255) for i in (0, 2, 4)]
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*rgb, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Alpha"].default_value = alpha
    m.diffuse_color = (*rgb, alpha)
    if alpha < 1:
        m.surface_render_method = "BLENDED"
    m["hex"] = hexcol; m["alpha"] = alpha
    MATS[name] = m
    return m


def coll(name):
    if name not in COLLS:
        c = bpy.data.collections.new(name)
        bpy.context.scene.collection.children.link(c)
        COLLS[name] = c
    return COLLS[name]


def obj(name, system, mat, v, f=None, tris=None):
    if isinstance(v, Mesh):
        v, f = v.v, v.f
    me = bpy.data.meshes.new(name)
    me.from_pydata(np.asarray(v, float).tolist(), [], [list(map(int, x)) for x in f])
    me.validate()
    bm = bmesh.new(); bm.from_mesh(me)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me); bm.free()
    o = bpy.data.objects.new(name, me)
    coll(system).objects.link(o)
    me.materials.append(MATS[mat])
    if tris:
        cur = sum(len(p.vertices) - 2 for p in me.polygons)
        if cur > tris:
            md = o.modifiers.new("d", "DECIMATE")
            md.ratio = tris / cur
            dg = bpy.context.evaluated_depsgraph_get()
            new = bpy.data.meshes.new_from_object(o.evaluated_get(dg))
            o.modifiers.clear()
            old = o.data; o.data = new
            bpy.data.meshes.remove(old); new.name = name
            new.validate()
    o.data.shade_smooth()
    return o


def fobj(name, system, mat, field, tris=None, smooth=3):
    v, f = field.mesh(smooth)
    return obj(name, system, mat, v, f, tris)
