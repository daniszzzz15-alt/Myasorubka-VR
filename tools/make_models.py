"""Builds all game models in Blender (python module bpy) and writes compact text files to models/.
Run:  python3 tools/make_models.py     (needs: bpy, numpy, scikit-image)
Coordinates are Godot's: +Y up, -Z forward."""
import base64, json, math, os, sys
import numpy as np
import bpy, bmesh
from mathutils import Vector, Matrix
from skimage import measure

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "models")
os.makedirs(OUT, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)

# vertex alpha marks what the game may re-tint
FIX, SKIN, SHIRT, PANTS = 255, 192, 128, 64


# ------------------------------------------------------------------ signed distance helpers
def cap(a, b, ra, rb=None):
    a, b = np.array(a, float), np.array(b, float)
    rb = ra if rb is None else rb
    ab = b - a

    def f(p):
        t = np.clip((p - a) @ ab / (ab @ ab + 1e-12), 0, 1)
        return np.linalg.norm(p - a - t[..., None] * ab, axis=-1) - (ra + (rb - ra) * t)
    return f


def ell(c, r):
    c, r = np.array(c, float), np.array(r, float)

    def f(p):
        k0 = np.linalg.norm((p - c) / r, axis=-1)
        k1 = np.linalg.norm((p - c) / r ** 2, axis=-1)
        return k0 * (k0 - 1) / np.maximum(k1, 1e-6)
    return f


def smin(a, b, k):
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0, 1)
    return b + (a - b) * h - k * h * (1 - h)


def sdf_mesh(prims, lo, hi, res, k=0.015):
    axes = [np.arange(lo[i], hi[i] + res, res) for i in range(3)]
    p = np.stack(np.meshgrid(*axes, indexing="ij"), -1)
    d = prims[0](p)
    for f in prims[1:]:
        d = smin(d, f(p), k)
    v, f, _, _ = measure.marching_cubes(np.pad(d, 1, constant_values=1.0), 0.0, spacing=(res,) * 3)
    v += np.array(lo) - res
    return v, f[:, ::-1]


# ------------------------------------------------------------------ export
def to_object(v, f, tris=None):
    me = bpy.data.meshes.new("m")
    me.from_pydata(v.tolist(), [], [list(map(int, x)) for x in f])
    me.validate()
    bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.recalc_face_normals(bm, faces=bm.faces); bm.to_mesh(me); bm.free()
    o = bpy.data.objects.new("m", me)
    bpy.context.scene.collection.objects.link(o)
    cur = sum(len(p.vertices) - 2 for p in me.polygons)
    if tris and cur > tris:
        md = o.modifiers.new("d", "DECIMATE"); md.ratio = tris / cur
        new = bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get()))
        o.modifiers.clear(); o.data = new; new.validate()
    return o


def pack(me, colorfn, sharp=50):
    """-> dict with base64 int16 positions (mm/10), int8 normals, rgba colours, uint16 indices"""
    me.shade_smooth()
    me.set_sharp_from_angle(angle=math.radians(sharp))
    me.calc_loop_triangles()
    normals = me.corner_normals
    index, P, N, C, I = {}, [], [], [], []
    for t in me.loop_triangles:
        cen = sum((me.vertices[i].co for i in t.vertices), Vector()) / 3
        col = colorfn(cen, t.polygon_index)
        tri = []
        for li, vi in zip(t.loops, t.vertices):
            n = normals[li].vector
            nq = tuple(int(round(max(-1, min(1, c)) * 127)) for c in n)
            key = (vi, nq, col)
            if key not in index:
                index[key] = len(P)
                P.append(tuple(int(round(c * 10000)) for c in me.vertices[vi].co)); N.append(nq); C.append(col)
            tri.append(index[key])
        # Godot treats clockwise triangles as front faces
        I.extend((tri[0], tri[2], tri[1]))
    assert len(P) < 65535
    b = lambda a, t: base64.b64encode(np.array(a, t).tobytes()).decode()
    return {"p": b(P, np.int16), "n": b(N, np.int8), "c": b(C, np.uint8), "i": b(I, np.uint16)}


def save(name, meshes):
    path = os.path.join(OUT, name + ".json")
    with open(path, "w") as fh:
        fh.write("{\n" + ",\n".join(f'"{k}":{json.dumps(v, separators=(",", ":"))}' for k, v in meshes.items()) + "\n}\n")
    print(name, os.path.getsize(path) // 1024, "KB")
    assert os.path.getsize(path) < 62000, name


def rgb(h, a=FIX):
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), a)


def seg(prims, lo, hi, res, tris, colorfn, k=0.015):
    v, f = sdf_mesh(prims, lo, hi, res, k)
    o = to_object(v, f, tris)
    d = pack(o.data, lambda c, i: colorfn(c), sharp=60)
    bpy.data.objects.remove(o)
    return d


SK, SH, PT = rgb("ffffff", SKIN), rgb("ffffff", SHIRT), rgb("ffffff", PANTS)
DARK, HAIR, SHOE, BELT = rgb("17130f"), rgb("2e2019"), rgb("1d1b1b"), rgb("241a12")
LIP, WHITE = rgb("9c4a45"), rgb("eee9e0")


# The people, their organs and the player's arms come from the anatomy model: see from_anatomy.py


# ------------------------------------------------------------------ weapons : grip at origin, barrel / blade toward -Z
class W:
    def __init__(self):
        self.bm = bmesh.new()
        self.cols = []

    def _color(self, faces, col):
        for _ in faces:
            self.cols.append(col)

    def _merge(self, tmp, col):
        me = bpy.data.meshes.new("t"); tmp.to_mesh(me); tmp.free()
        before = len(self.bm.faces)
        self.bm.from_mesh(me)
        self.bm.faces.ensure_lookup_table()
        self._color(range(len(self.bm.faces) - before), col)
        bpy.data.meshes.remove(me)

    def box(self, c, s, col, rx=0.0, bev=0.0):
        t = bmesh.new()
        bmesh.ops.create_cube(t, size=1)
        bmesh.ops.scale(t, vec=s, verts=t.verts)
        if bev > 0:
            bmesh.ops.bevel(t, geom=list(t.edges), offset=min(bev, min(s) * 0.45), segments=1, affect="EDGES", profile=0.5)
        bmesh.ops.transform(t, matrix=Matrix.Translation(c) @ Matrix.Rotation(rx, 4, "X"), verts=t.verts)
        self._merge(t, col)
        return self

    def cyl(self, a, b, r, col, n=10, r2=None):
        a, b = Vector(a), Vector(b)
        t = bmesh.new()
        d = b - a
        bmesh.ops.create_cone(t, cap_ends=True, segments=n, radius1=r, radius2=r if r2 is None else r2, depth=d.length)
        rot = Vector((0, 0, 1)).rotation_difference(d.normalized()).to_matrix().to_4x4()
        bmesh.ops.transform(t, matrix=Matrix.Translation((a + b) / 2) @ rot, verts=t.verts)
        self._merge(t, col)
        return self

    def prism(self, outline, width, col):
        """outline: points (z, y) in the side plane, extruded along X"""
        t = bmesh.new()
        lo = [t.verts.new((-width / 2, y, z)) for z, y in outline]
        hi = [t.verts.new((width / 2, y, z)) for z, y in outline]
        t.faces.new(lo); t.faces.new(hi[::-1])
        for i in range(len(outline)):
            j = (i + 1) % len(outline)
            t.faces.new((lo[j], lo[i], hi[i], hi[j]))
        bmesh.ops.recalc_face_normals(t, faces=t.faces)
        self._merge(t, col)
        return self

    def done(self):
        me = bpy.data.meshes.new("w")
        self.bm.to_mesh(me); self.bm.free()
        cols = self.cols
        d = pack(me, lambda c, i: cols[i], sharp=35)
        bpy.data.meshes.remove(me)
        return d


METAL, BLACK, STEEL, WOOD = rgb("4a4f57"), rgb("22242a"), rgb("c9d1d9"), rgb("7a4a28")
RED, GOLD, OLIVE, ORANGE, BRASS = rgb("a8231f"), rgb("c9a13b"), rgb("4d5a30"), rgb("d9701e"), rgb("b08a3e")


def grip(w, col=BLACK):
    w.box((0, -0.035, 0.012), (0.03, 0.095, 0.045), col, rx=-0.25, bev=0.008)


def weapons():
    a, b = {}, {}
    w = W(); grip(w)
    w.box((0, 0.028, -0.055), (0.033, 0.042, 0.19), METAL, bev=0.006).box((0, 0.002, -0.05), (0.028, 0.02, 0.13), BLACK, bev=0.004)
    w.box((0, -0.018, -0.038), (0.008, 0.008, 0.05), BLACK).box((0, 0.054, -0.14), (0.006, 0.01, 0.008), BLACK)
    w.box((0, 0.054, 0.03), (0.022, 0.01, 0.01), BLACK).cyl((0, 0.03, -0.15), (0, 0.03, -0.158), 0.009, BLACK)
    a["pistol"] = w.done()
    w = W(); grip(w, WOOD)
    w.box((0, 0.025, -0.02), (0.03, 0.045, 0.09), STEEL, bev=0.006).cyl((0, 0.022, -0.005), (0, 0.022, -0.065), 0.028, METAL, 9)
    w.cyl((0, 0.038, -0.065), (0, 0.038, -0.25), 0.012, STEEL, 8).box((0, 0.018, -0.14), (0.012, 0.016, 0.14), STEEL)
    w.box((0, 0.056, -0.24), (0.005, 0.012, 0.012), RED).box((0, -0.018, -0.035), (0.008, 0.008, 0.05), METAL)
    a["revolver"] = w.done()
    w = W(); grip(w, WOOD)
    w.box((0, 0.028, -0.06), (0.042, 0.055, 0.2), METAL, bev=0.008).cyl((0, 0.045, -0.15), (0, 0.045, -0.62), 0.016, BLACK)
    w.cyl((0, 0.012, -0.15), (0, 0.012, -0.55), 0.014, METAL).box((0, 0.012, -0.36), (0.045, 0.042, 0.16), WOOD, bev=0.012)
    w.prism([(0.04, 0.045), (0.27, 0.025), (0.28, -0.07), (0.23, -0.072), (0.06, -0.005)], 0.036, WOOD)
    a["shotgun"] = w.done()
    w = W(); grip(w)
    w.box((0, 0.035, -0.07), (0.042, 0.065, 0.27), METAL, bev=0.008).box((0, 0.035, -0.29), (0.046, 0.05, 0.18), BLACK, bev=0.01)
    w.cyl((0, 0.042, -0.38), (0, 0.042, -0.55), 0.011, BLACK).cyl((0, 0.042, -0.52), (0, 0.042, -0.57), 0.017, METAL, 8)
    w.box((0, -0.055, -0.12), (0.03, 0.13, 0.055), BLACK, rx=0.22, bev=0.006).box((0, 0.085, -0.05), (0.018, 0.03, 0.08), BLACK, bev=0.004)
    w.prism([(0.06, 0.06), (0.3, 0.05), (0.31, -0.05), (0.26, -0.05), (0.07, 0.008)], 0.034, BLACK)
    a["rifle"] = w.done()
    w = W(); grip(w)
    w.box((0, 0.03, -0.04), (0.042, 0.06, 0.2), BLACK, bev=0.01).cyl((0, 0.035, -0.14), (0, 0.035, -0.23), 0.018, METAL)
    w.box((0, -0.095, 0.012), (0.024, 0.1, 0.038), METAL, rx=-0.25).box((0, -0.02, -0.11), (0.028, 0.07, 0.035), BLACK, bev=0.008)
    w.box((0, 0.066, -0.04), (0.012, 0.018, 0.12), METAL).cyl((0, 0.045, 0.06), (0, 0.045, 0.16), 0.008, METAL, 6)
    a["smg"] = w.done()
    w = W(); grip(w)
    w.box((0, 0.02, -0.06), (0.1, 0.095, 0.2), METAL, bev=0.02)
    for k in range(6):
        ang = k * math.pi / 3
        x, y = 0.03 * math.cos(ang), 0.02 + 0.03 * math.sin(ang)
        w.cyl((x, y, -0.16), (x, y, -0.56), 0.011, BLACK, 7)
    for z in (-0.3, -0.53):
        w.cyl((0, 0.02, z), (0, 0.02, z - 0.025), 0.048, METAL, 10)
    w.cyl((-0.085, -0.02, -0.04), (-0.085, -0.02, -0.14), 0.04, OLIVE, 10).box((0, 0.11, -0.1), (0.02, 0.025, 0.12), BLACK, bev=0.006)
    a["minigun"] = w.done()
    w = W(); grip(w)
    w.cyl((0, 0.075, 0.28), (0, 0.075, -0.42), 0.055, OLIVE, 12).cyl((0, 0.075, -0.38), (0, 0.075, -0.45), 0.068, BLACK, 12)
    w.cyl((0, 0.075, 0.25), (0, 0.075, 0.33), 0.055, BLACK, 12, 0.075).cyl((0, 0.075, -0.45), (0, 0.075, -0.52), 0.035, RED, 10, 0.004)
    w.box((0, -0.02, -0.17), (0.03, 0.09, 0.035), BLACK, bev=0.006).box((0.065, 0.12, -0.12), (0.02, 0.045, 0.06), METAL, bev=0.004)
    a["rocket"] = w.done()
    w = W()
    w.cyl((0, -0.035, 0), (0, 0.04, 0), 0.04, OLIVE, 10).cyl((0, 0.04, 0), (0, 0.055, 0), 0.04, OLIVE, 10, 0.02)
    w.cyl((0, -0.05, 0), (0, -0.035, 0), 0.022, OLIVE, 10, 0.04).cyl((0, 0.055, 0), (0, 0.078, 0), 0.015, METAL, 8)
    w.box((0.02, 0.055, 0), (0.012, 0.075, 0.018), STEEL).cyl((-0.02, 0.075, 0), (-0.02, 0.075, 0.004), 0.016, GOLD, 10)
    a["grenade"] = w.done()
    # --- melee
    w = W()
    w.cyl((0, 0, 0.14), (0, 0, -0.09), 0.017, BLACK, 8).cyl((0, 0, 0.14), (0, 0, 0.155), 0.021, GOLD, 8)
    for z in (0.1, 0.05, 0.0, -0.05):
        w.cyl((0, 0, z), (0, 0, z - 0.012), 0.019, RED, 8)
    w.cyl((0, 0, -0.09), (0, 0, -0.102), 0.042, GOLD, 12).box((0, 0, -0.125), (0.009, 0.032, 0.05), GOLD)
    w.prism([(-0.14, -0.015), (-0.5, -0.008), (-0.8, 0.008), (-0.9, 0.04), (-0.82, 0.036), (-0.5, 0.022), (-0.14, 0.015)], 0.006, STEEL)
    b["katana"] = w.done()
    w = W()
    w.cyl((0, 0, 0.14), (0, 0, -0.5), 0.018, WOOD, 8).box((0, 0, 0.11), (0.042, 0.042, 0.06), BLACK, bev=0.01)
    w.prism([(-0.4, 0.035), (-0.5, 0.035), (-0.56, 0.16), (-0.5, 0.185), (-0.42, 0.185), (-0.34, 0.15)], 0.022, RED)
    w.prism([(-0.56, 0.16), (-0.5, 0.205), (-0.42, 0.205), (-0.34, 0.15), (-0.42, 0.185), (-0.5, 0.185)], 0.01, STEEL)
    w.box((0, -0.035, -0.45), (0.03, 0.05, 0.08), METAL, bev=0.008)
    b["axe"] = w.done()
    w = W()
    w.box((0, 0, 0.02), (0.022, 0.032, 0.12), BLACK, bev=0.008).box((0, 0, -0.045), (0.02, 0.055, 0.012), METAL)
    w.prism([(-0.05, -0.02), (-0.21, -0.016), (-0.27, 0.012), (-0.2, 0.018), (-0.05, 0.018)], 0.005, STEEL)
    b["knife"] = w.done()
    w = W()
    w.box((0, 0.01, -0.04), (0.11, 0.13, 0.22), ORANGE, bev=0.025).cyl((-0.06, 0.04, -0.02), (-0.06, 0.04, -0.1), 0.035, BLACK, 10)
    w.box((0, 0.012, 0.11), (0.03, 0.03, 0.12), BLACK, bev=0.008).box((0, -0.05, 0.04), (0.028, 0.03, 0.14), BLACK, bev=0.008)
    w.box((0, 0.105, -0.11), (0.1, 0.018, 0.018), BLACK).box((-0.05, 0.075, -0.11), (0.018, 0.07, 0.018), BLACK)
    w.box((0.05, 0.075, -0.11), (0.018, 0.07, 0.018), BLACK).box((0, 0, -0.42), (0.012, 0.085, 0.55), METAL, bev=0.004)
    w.cyl((-0.007, 0, -0.69), (0.007, 0, -0.69), 0.043, METAL, 12)
    for i in range(14):
        z = -0.18 - i * 0.037
        for sgn in (1, -1):
            w.prism([(z, sgn * 0.042), (z - 0.022, sgn * 0.062), (z - 0.026, sgn * 0.042)], 0.008, STEEL)
    b["chainsaw"] = w.done()
    w = W()
    w.cyl((0, 0, 0.12), (0, 0, -0.56), 0.019, WOOD, 8).box((0, 0, 0.09), (0.04, 0.04, 0.09), BLACK, bev=0.01)
    w.box((0, 0, -0.6), (0.1, 0.23, 0.1), METAL, bev=0.018)
    w.box((0, 0.122, -0.6), (0.104, 0.012, 0.104), STEEL, bev=0.004).box((0, -0.122, -0.6), (0.104, 0.012, 0.104), STEEL, bev=0.004)
    b["hammer"] = w.done()
    w = W()
    w.cyl((0, 0, 0.11), (0, 0, -0.18), 0.016, BLACK, 10).cyl((0, 0, 0.11), (0, 0, 0.13), 0.025, WOOD, 10)
    w.cyl((0, 0, -0.18), (0, 0, -0.66), 0.018, WOOD, 10, 0.036).cyl((0, 0, -0.66), (0, 0, -0.69), 0.036, WOOD, 10, 0.02)
    for i, (z, ang) in enumerate([(-0.55, 0), (-0.6, 2.1), (-0.52, 4.0), (-0.63, 1.0), (-0.57, 3.1), (-0.5, 5.2)]):
        x, y = math.cos(ang), math.sin(ang)
        w.cyl((x * 0.025, y * 0.025, z), (x * 0.075, y * 0.075, z), 0.006, STEEL, 5, 0.0005)
    b["bat"] = w.done()
    save("weapons_guns", {k: a[k] for k in list(a)[:4]})
    save("weapons_heavy", {k: a[k] for k in list(a)[4:]})
    save("weapons_melee", b)


# ------------------------------------------------------------------ gibs: loose chunks
def rock(r, seed, col, tris=80):
    rng = np.random.default_rng(seed)
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=2, radius=r)
    for v in bm.verts:
        v.co *= 1 + rng.uniform(-0.45, 0.35)
    me = bpy.data.meshes.new("r"); bm.to_mesh(me); bm.free()
    cols = [col, rgb("7d1210"), rgb("a3201b")]
    d = pack(me, lambda c, i: cols[int(abs(c.x * 977 + c.y * 353) * 10) % 3], sharp=25)
    bpy.data.meshes.remove(me)
    return d


def gibs():
    m = {"chunk_a": rock(0.045, 1, rgb("8e1714")), "chunk_b": rock(0.032, 2, rgb("b8332a")), "chunk_fat": rock(0.028, 3, rgb("d9a86a"))}
    save("gibs", m)


if __name__ == "__main__":
    weapons(); gibs()
