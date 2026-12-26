"""Turns the Blender anatomy model (tools/anatomy/) into the game's people.

Run:  python3 tools/from_anatomy.py [path/to/model.json]     (needs: bpy, numpy)

The skin is simplified, sliced into the parts the game can tear off and dressed with vertex
colours. The skeleton, organs and vessels go inside every part (shown once it is cut open),
loose organs become gore chunks, and the right arm becomes the player's arms.
Output: models/anat_NN.dat (one zlib+base64 blob split into small text files).
"""
import base64, json, math, os, struct, sys, zlib
import numpy as np
import bpy, bmesh
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "models")
SRC = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "anatomy", "out", "model.json")

FIX, SKIN, SHIRT, PANTS = 255, 192, 128, 64          # vertex alpha marks what the game may re-tint
WHITE_SKIN, WHITE_SHIRT, WHITE_PANTS = (255, 255, 255, SKIN), (255, 255, 255, SHIRT), (255, 255, 255, PANTS)
HAIR, SHOE, BELT = (46, 32, 25, FIX), (32, 29, 28, FIX), (36, 26, 18, FIX)


def V(*a):
    return np.array(a, float)


# joints of the anatomy model (Blender space: z up, face towards -y), given for the +x side
J_PELVIS, J_ABDOMEN, J_CHEST, J_NECK = V(0, 0.005, 0.935), V(0, 0.003, 1.035), V(0, 0.003, 1.18), V(0, 0.013, 1.495)
J_SHOULDER, J_ELBOW, J_WRIST = V(0.192, 0.012, 1.398), V(0.245, 0.018, 1.120), V(0.291, 0.002, 0.872)
J_HIP, J_KNEE = V(0.092, 0.010, 0.905), V(0.096, 0.000, 0.500)


def side(p, s):
    return V(p[0] * s, p[1], p[2])


def to_godot(p):
    """(x, y, z) -> (-x, z, y): +Y up, the face towards -Z, the person's left at -X."""
    p = np.asarray(p, float)
    return np.stack([-p[..., 0], p[..., 2], p[..., 1]], -1)


# ------------------------------------------------------------------ source objects
rows = {r["n"]: r for r in json.load(open(SRC, encoding="utf-8"))}


def source(name):
    r = rows[name]
    v = np.frombuffer(base64.b64decode(r["v"]), np.int16).reshape(-1, 3).astype(float) * 0.00006
    t = np.frombuffer(base64.b64decode(r["i"]), np.uint32 if r["w"] else np.uint16).reshape(-1, 3)
    c = r["c"]
    return v, t, (int(c[0:2], 16), int(c[2:4], 16), int(c[4:6], 16), FIX)


def make_object(v, t):
    me = bpy.data.meshes.new("m")
    me.from_pydata(v.tolist(), [], t.tolist())
    me.validate()
    o = bpy.data.objects.new("m", me)
    bpy.context.scene.collection.objects.link(o)
    return o


def decimated(name_or_vt, tris):
    """-> (verts, tris, normals) of a simplified copy."""
    v, t = name_or_vt
    o = make_object(v, t)
    if len(t) > tris:
        md = o.modifiers.new("d", "DECIMATE")
        md.ratio = tris / len(t)
        new = bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get()))
        o.modifiers.clear()
        o.data = new
    out = mesh_arrays(o)
    bpy.data.objects.remove(o)
    return out


def mesh_arrays(o):
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.normal_update()
    bm.verts.index_update()
    v = np.array([p.co for p in bm.verts], float).reshape(-1, 3)
    n = np.array([p.normal for p in bm.verts], float).reshape(-1, 3)
    t = np.array([[p.index for p in f.verts] for f in bm.faces], int).reshape(-1, 3)
    bm.free()
    return v, t, n


# ------------------------------------------------------------------ which part a point belongs to
def arm_boundary(z):
    """|x| beyond which a point belongs to an arm: the line runs through the gap beside the body."""
    if z > 1.47 or z < 0.62:
        return 9.0
    if z < 1.32:
        return float(np.interp(z, [0.95, 1.10, 1.20], [0.200, 0.176, 0.170]))
    return 0.170 + (z - 1.32) * 0.138


def hip_line(x):
    return 0.83 + 0.6 * max(0.0, abs(x) - 0.03)


def region(c):
    x, y, z = c
    s = 1 if x > 0 else -1            # +x is the person's left side
    pre = "l_" if x > 0 else "r_"
    if abs(x) > arm_boundary(z):
        upper = J_ELBOW - J_SHOULDER
        return pre + ("upper" if np.dot(c - side(J_ELBOW, s), side(upper, s)) < 0 else "fore")
    if z > 1.495:
        return "head"
    if z > 1.18:
        return "chest"
    if z > 1.035:
        return "abdomen"
    if z > hip_line(x):
        return "pelvis"
    return pre + ("thigh" if z > 0.50 else "shin")


# ------------------------------------------------------------------ from the model's pose to the parts' own space
def rot_between(a, b):
    a, b = Vector(a).normalized(), Vector(b).normalized()
    return np.array(a.rotation_difference(b).to_matrix(), float)


JOINT = {"pelvis": J_PELVIS, "abdomen": J_ABDOMEN, "chest": J_CHEST, "head": J_NECK}
for s, pre in ((1, "l_"), (-1, "r_")):
    JOINT[pre + "upper"] = side(J_SHOULDER, s)
    JOINT[pre + "fore"] = side(J_ELBOW, s)
    JOINT[pre + "thigh"] = side(J_HIP, s)
    JOINT[pre + "shin"] = side(J_KNEE, s)

PARENT = {"abdomen": "pelvis", "chest": "abdomen", "head": "chest", "l_upper": "chest", "r_upper": "chest",
          "l_fore": "l_upper", "r_fore": "r_upper", "l_thigh": "pelvis", "r_thigh": "pelvis", "l_shin": "l_thigh", "r_shin": "r_thigh"}

FORE_LEN = float(np.linalg.norm(J_WRIST - J_ELBOW))
UPPER_LEN = float(np.linalg.norm(J_ELBOW - J_SHOULDER))


def turn_each(v, axis, angle):
    """Rotates every vector by its own angle around the same axis."""
    k = np.asarray(axis, float)
    k = k / np.linalg.norm(k)
    angle = np.asarray(angle)[..., None]
    c, s = np.cos(angle), np.sin(angle)
    return v * c + np.cross(k, v) * s + k * (v @ k)[..., None] * (1 - c)


def local(part, p, n=None):
    """Blender points of one part -> the part's space. Arms are straightened to hang along -Y and
    the forearm is turned so that the thumb points forward and the palm towards the body."""
    g = to_godot(np.asarray(p, float) - JOINT[part])
    gn = None if n is None else to_godot(n)
    if part.endswith("upper") or part.endswith("fore"):
        s = 1 if part.startswith("l_") else -1
        R = rot_between(to_godot(side(J_ELBOW - J_SHOULDER, s)), (0, -1, 0))
        g = g @ R.T
        if gn is not None:
            gn = gn @ R.T
        if part.endswith("fore"):
            bone = R @ to_godot(side(J_WRIST - J_ELBOW, s))
            rest = Vector(bone).normalized().rotation_difference(Vector((0, -1, 0)))
            # nothing at the elbow (no gap there), fully straight a few centimetres further down
            ease = np.clip(-g[..., 1] / 0.08, 0, 1)
            ease = ease * ease * (3 - 2 * ease)
            g = turn_each(g, rest.axis, rest.angle * ease)
            if gn is not None:
                gn = turn_each(gn, rest.axis, rest.angle * ease)
            turn = -math.pi / 2 if part.startswith("l_") else math.pi / 2
            t = np.clip(-g[..., 1] / FORE_LEN, 0, 1)
            a = turn * t * t * (3 - 2 * t)
            g = turn_each(g, (0, 1, 0), a)
            if gn is not None:
                gn = turn_each(gn, (0, 1, 0), a)
    return g if n is None else (g, gn)


# ------------------------------------------------------------------ mesh collection
class Mesh:
    def __init__(self):
        self.p, self.n, self.c, self.i, self.index = [], [], [], [], {}

    def tri(self, keys, pos, nor, col):
        ids = []
        for k, p, n in zip(keys, pos, nor):
            full = (k, col)
            if full not in self.index:
                self.index[full] = len(self.p)
                self.p.append(p)
                self.n.append(n)
                self.c.append(col)
            ids.append(self.index[full])
        # Godot treats clockwise triangles as front faces
        self.i.extend((ids[0], ids[2], ids[1]))

    def add(self, v, t, n, col, tag):
        for f in t:
            self.tri([(tag, int(k)) for k in f], v[f], n[f], col)

    def shaded(self, v, t, n, cols, tag):
        """Like add(), with a colour for every vertex."""
        for f in t:
            ids = []
            for k in f:
                full = ((tag, int(k)), None)
                if full not in self.index:
                    self.index[full] = len(self.p)
                    self.p.append(v[k])
                    self.n.append(n[k])
                    self.c.append(cols[k])
                ids.append(self.index[full])
            self.i.extend((ids[0], ids[2], ids[1]))

    def blob(self):
        assert len(self.p) < 65535
        p = np.round(np.array(self.p).reshape(-1, 3) * 10000).astype(np.int16)
        nn = np.array(self.n).reshape(-1, 3)
        nn = nn / np.maximum(np.linalg.norm(nn, axis=1)[:, None], 1e-9)
        # positions and indices as differences from the previous one (wrapping), they pack far better
        idx = np.array(self.i, np.int64)
        dp = np.diff(p.astype(np.int64), axis=0, prepend=np.zeros((1, 3), np.int64))
        di = np.diff(idx, prepend=0)
        return (dp.astype(np.uint16).tobytes(), np.round(nn * 127).astype(np.int8).tobytes(), np.array(self.c, np.uint8).tobytes(),
                di.astype(np.uint16).tobytes())


meshes = {}
extra = {}


def mesh(key):
    return meshes.setdefault(key, Mesh())


PARTS = ["pelvis", "abdomen", "chest", "head", "l_upper", "l_fore", "r_upper", "r_fore", "l_thigh", "l_shin", "r_thigh", "r_shin"]


# ------------------------------------------------------------------ the skin
COLLAR = 1.473
HAIR_AT, HAIR_UP = V(0, -0.072, 1.706), V(0, 0.535, 0.845)   # the hairline is a slanted plane


def prepare_skin():
    v, t, _ = source("Кожа")
    o = make_object(v, t)
    bpy.context.view_layer.objects.active = o

    def zone(p):
        x, z = abs(p[0]), p[2]
        if z > 1.50:
            return "head"
        if x > 0.255 and z < 0.875:
            return "hand"
        if z < 0.095:
            return "foot"
        return "body"

    goal = {"head": 6200, "hand": 5200, "foot": 1500, "body": 9500}
    for name in ("head", "hand", "foot", "body"):
        have = sum(1 for p in o.data.polygons if zone(p.center) == name)
        bpy.ops.object.mode_set(mode="EDIT")
        bm = bmesh.from_edit_mesh(o.data)
        for f in bm.faces:
            f.select = False
        for e in bm.edges:
            e.select = False
        for p in bm.verts:
            p.select = zone(p.co) == name
        bm.select_mode = {"VERT"}
        bm.select_flush_mode()
        bmesh.update_edit_mesh(o.data)
        ratio = min(1.0, goal[name] / max(1, have))
        bpy.ops.mesh.decimate(ratio=ratio)
        bpy.ops.object.mode_set(mode="OBJECT")
        print("skin", name, have, "->", sum(1 for p in o.data.polygons if zone(p.center) == name))

    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bm.normal_update()

    def cut(co, no, pred):
        faces = [f for f in bm.faces if pred(f.calc_center_median())]
        geom = set(faces)
        for f in faces:
            geom.update(f.edges)
            geom.update(f.verts)
        bmesh.ops.bisect_plane(bm, geom=list(geom), dist=1e-6, plane_co=co, plane_no=no)

    for z in (1.495, 1.18, 1.035):
        cut((0, 0, z), (0, 0, 1), lambda c, z=z: abs(c.x) < arm_boundary(c.z) and abs(c.z - z) < 0.05)
    for z in (1.012, 0.985):
        cut((0, 0, z), (0, 0, 1), lambda c, z=z: abs(c.x) < 0.2 and abs(c.z - z) < 0.05)
    cut((0, 0, COLLAR), (0, 0, 1), lambda c: abs(c.x) < 0.11 and abs(c.z - COLLAR) < 0.04)
    cut(tuple(HAIR_AT), tuple(HAIR_UP), lambda c: c.z > 1.58)
    cut((0, 0, 0.50), (0, 0, 1), lambda c: abs(c.z - 0.50) < 0.05 and abs(c.x) < 0.2)
    cut((0, 0, 0.10), (0, 0, 1), lambda c: abs(c.z - 0.10) < 0.04)
    for s in (1, -1):
        # arm / torso, elbow, sleeve end, leg / hips
        cut((s * 0.1714, 0, 1.33), (s * 1.0, 0, -0.138), lambda c, s=s: c.x * s > 0.11 and 1.14 < c.z < 1.475)
        bone = side(J_ELBOW - J_SHOULDER, s)
        for at in (side(J_ELBOW, s), side(J_SHOULDER, s) + bone * 0.62):
            cut(tuple(at), tuple(bone), lambda c, s=s, at=at: c.x * s > 0.168 and abs(c.z - at[2]) < 0.06)
        cut((s * 0.03, 0, 0.83), (-s * 0.6, 0, 1.0), lambda c, s=s: c.x * s > 0.03 and abs(c.x) < 0.2 and 0.76 < c.z < 0.98)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bm.normal_update()
    bpy.data.objects.remove(o)
    return bm


def skin_colour(part, c):
    x, y, z = c
    s = 1 if x > 0 else -1
    if part == "head":
        ear = abs(x) > 0.070 and z < 1.66
        return HAIR if np.dot(c - HAIR_AT, HAIR_UP) > 0 and not ear else WHITE_SKIN
    if part == "chest":
        return WHITE_SKIN if z > COLLAR and abs(x) < 0.11 else WHITE_SHIRT
    if part == "abdomen":
        return WHITE_SHIRT
    if part == "pelvis":
        if 0.985 < z < 1.012:
            return BELT
        return WHITE_SHIRT if z > 1.0 else WHITE_PANTS
    if part.endswith("upper"):
        t = np.dot(c - side(J_SHOULDER, s), side(J_ELBOW - J_SHOULDER, s)) / UPPER_LEN ** 2
        return WHITE_SHIRT if t < 0.62 else WHITE_SKIN
    if part.endswith("fore"):
        return WHITE_SKIN
    return WHITE_PANTS


def build_people():
    bm = prepare_skin()
    bm.verts.index_update()
    used = {}
    for f in bm.faces:
        c = np.array(f.calc_center_median(), float)
        part = region(c)
        if part.endswith("shin") and c[2] < 0.10:
            continue        # the feet get boots below
        v = np.array([p.co for p in f.verts], float)
        n = np.array([p.normal for p in f.verts], float)
        g, gn = local(part, v, n)
        mesh(part).tri([("skin", p.index) for p in f.verts], g, gn, skin_colour(part, c))
        for p in f.verts:
            used.setdefault(part, {})[p.index] = np.array(p.co, float)
    fill_joints(bm, seams(used))

    # boots: the hull of each foot, slightly bigger
    skin_v, _, _ = source("Кожа")
    for s, part in ((1, "l_shin"), (-1, "r_shin")):
        foot = skin_v[(skin_v[:, 2] < 0.115) & (skin_v[:, 0] * s > 0)]
        hb = bmesh.new()
        for p in foot[::3]:
            hb.verts.new(p)
        res = bmesh.ops.convex_hull(hb, input=hb.verts)
        bmesh.ops.delete(hb, geom=[g for g in res["geom_interior"] if isinstance(g, bmesh.types.BMVert)], context="VERTS")
        bmesh.ops.triangulate(hb, faces=hb.faces)
        hb.normal_update()
        hb.verts.index_update()
        v = np.array([p.co for p in hb.verts], float)
        n = np.array([p.normal for p in hb.verts], float)
        t = np.array([[p.index for p in f.verts] for f in hb.faces])
        hb.free()
        bv, bt, bn = decimated((v + n * 0.005, t), 260)
        for f in bt:
            g, gn = local(part, bv[f], bn[f])
            mesh(part).tri([("boot" + part, int(k), int(f[0]), int(f[1])) for k in f], g, gn, SHOE)

    face_details(bm)
    nails()
    bm.free()


def seams(used):
    """Where every part joins its parent: the opening's centre, plane and half widths, in both spaces."""
    out, planes = {}, {}
    for part, parent in PARENT.items():
        shared = [used[part][k] for k in used[part] if k in used[parent]]
        assert len(shared) > 6, part
        ring = np.array(shared)
        mean = ring.mean(0)
        _, _, axes = np.linalg.svd(ring - mean)
        u, w, n = axes[0], axes[1], axes[2]
        if part in ("head", "abdomen", "chest"):
            u, w, n = V(1, 0, 0), V(0, 1, 0), V(0, 0, 1)          # level cuts
        pu, pw = (ring - mean) @ u, (ring - mean) @ w
        centre = mean + u * (pu.max() + pu.min()) / 2 + w * (pw.max() + pw.min()) / 2
        inside_child = np.array(list(used[part].values())).mean(0)
        if np.dot(inside_child - centre, n) < 0:
            n = -n                                               # from the parent into the part
        planes[part] = (centre, n, max(pu.max() - pu.min(), pw.max() - pw.min()) / 2)
        entry = {"r": [round(float(pu.max() - pu.min()) / 2 * 1.02, 4), round(float(pw.max() - pw.min()) / 2 * 1.02, 4)]}
        for space, name in ((part, "own"), (parent, "parent")):
            c = local(space, centre)
            lu = local(space, centre + u * 0.004) - c
            ln = local(space, centre + n * 0.004) - c
            lu /= np.linalg.norm(lu)
            ln -= lu * np.dot(ln, lu)
            ln /= np.linalg.norm(ln)
            entry[name] = {"c": c.round(4).tolist(), "u": lu.round(4).tolist(), "n": ln.round(4).tolist()}
        out[part] = entry
        print("seam", part, entry["r"], "own", entry["own"]["c"], "normal", entry["own"]["n"])
    extra["seams"] = out
    return planes


BALLS = {"head": (V(0, 0.013, 1.497), 0.044), "upper": (J_SHOULDER, 0.043), "fore": (J_ELBOW, 0.0405),
         "thigh": (J_HIP, 0.058), "shin": (J_KNEE, 0.0525)}


def cap_openings(bm, part, n, where):
    """A shoulder or hip swings far from its joint: close the openings on both sides, a little inside."""
    parent = PARENT[part]
    edges = [e for e in bm.edges if len(e.link_faces) == 2 and {where[f.index] for f in e.link_faces} == {part, parent}]
    assert len(edges) > 6, part
    ring = [[(v.index, np.array(v.co, float)) for v in e.verts] for e in edges]
    mids = np.array([(a[1] + b[1]) / 2 for a, b in ring])
    long = np.array([np.linalg.norm(a[1] - b[1]) for a, b in ring])
    middle = (mids * long[:, None]).sum(0) / long.sum()
    for owner, facing in ((parent, n), (part, -n)):
        sunk = middle - facing * 0.008      # the rim meets the skin exactly, the middle is dished
        for a, b in ring:
            corners = [(-1, sunk), a, b]
            v = np.array([c[1] for c in corners])
            if np.cross(v[1] - v[0], v[2] - v[0]) @ facing < 0:
                corners = [corners[0], corners[2], corners[1]]
                v = v[[0, 2, 1]]
            g, gn = local(owner, v, np.tile(facing, (3, 1)))
            mesh(owner).tri([("cap" + part, c[0]) for c in corners], g, gn, skin_colour(owner, middle))


def fill_joints(bm, planes):
    """Each part keeps a narrow strip of its parent, tucked just under the skin, and a ball in the joint."""
    bm.faces.index_update()
    bm.edges.ensure_lookup_table()
    where = {f.index: region(np.array(f.calc_center_median(), float)) for f in bm.faces}
    for part, (centre, n, radius) in planes.items():
        parent = PARENT[part]
        if part.endswith(("upper", "thigh")):
            cap_openings(bm, part, n, where)
            continue
        for f in bm.faces:
            c = np.array(f.calc_center_median(), float)
            depth = np.dot(c - centre, n)
            reach = 0.045 if part in ("abdomen", "chest") else 0.017
            if not (-reach < depth < 0 and np.linalg.norm(c - centre) < radius + 0.03 and region(c) == parent):
                continue
            v = np.array([p.co for p in f.verts], float)
            normals = np.array([p.normal for p in f.verts], float)
            g, gn = local(part, v - normals * 0.0022, normals)
            mesh(part).tri([("band" + part, p.index) for p in f.verts], g, gn, skin_colour(parent, c))
    for part in PARENT:
        kind = part.split("_")[-1]
        if kind not in BALLS:
            continue
        at, r = BALLS[kind]
        at = side(at, -1 if part.startswith("r_") else 1)
        ball = bmesh.new()
        bmesh.ops.create_icosphere(ball, subdivisions=2, radius=r)
        bmesh.ops.triangulate(ball, faces=ball.faces)
        ball.normal_update()
        ball.verts.index_update()
        v = np.array([p.co for p in ball.verts], float) + at
        normals = np.array([p.normal for p in ball.verts], float)
        g, gn = local(part, v, normals)
        col = skin_colour(PARENT[part], at + V(0, 0, 0.002))
        for f in ball.faces:
            ids = [p.index for p in f.verts]
            mesh(part).tri([("ball" + part, k) for k in ids], g[ids], gn[ids], col)
        ball.free()


def face_details(skin_bm):
    """Brows, lips and lashes come from the model; the eyes are opened by laying them on the lids."""
    head = mesh("head")
    for name, tris, lift in (("Брови", 160, 0.0), ("Губы", 360, 0.0), ("Ресницы", 140, 0.0052)):
        v, t, col = source(name)
        dv, dt, dn = decimated((v, t), tris)
        dv = dv + V(0, -0.0006, lift)
        g, gn = local("head", dv, dn)
        head.add(g, dt, gn, col, name)
    bvh = BVHTree.FromBMesh(skin_bm)

    def on_skin(x, z, off):
        hit = bvh.ray_cast(Vector((x, -0.3, z)), Vector((0, 1, 0)))[0]
        y = hit.y if hit is not None else -0.085
        return V(x, y - off, z)

    def disc(cx, cz, rx, rz, off, col, tag, segs=14, rings=3, lens=False):
        pts = [on_skin(cx, cz, off)]
        for r in range(1, rings + 1):
            for k in range(segs):
                a = math.tau * k / segs
                ca, sa = math.cos(a), math.sin(a)
                if lens:
                    sa = math.copysign(abs(sa) ** 1.35, sa)
                pts.append(on_skin(cx + ca * rx * r / rings, cz + sa * rz * r / rings, off))
        pts = np.array(pts)
        tris = []
        for k in range(segs):
            tris.append((0, 1 + k, 1 + (k + 1) % segs))
        for r in range(rings - 1):
            a0, b0 = 1 + r * segs, 1 + (r + 1) * segs
            for k in range(segs):
                k1 = (k + 1) % segs
                tris.append((a0 + k, b0 + k, b0 + k1))
                tris.append((a0 + k, b0 + k1, a0 + k1))
        normals = np.tile(V(0, -1, 0), (len(pts), 1))
        g, gn = local("head", pts, normals)
        # make sure every triangle faces the front
        for f in tris:
            a, b, c = pts[f[0]], pts[f[1]], pts[f[2]]
            if np.cross(b - a, c - a)[1] > 0:
                f = (f[0], f[2], f[1])
            head.tri([(tag, int(k)) for k in f], g[list(f)], gn[list(f)], col)

    for s in (1, -1):
        x = s * 0.0322
        disc(x, 1.6340, 0.0128, 0.0058, 0.0016, (226, 219, 210, FIX), "white%d" % s, lens=True)
        disc(x - s * 0.0006, 1.6341, 0.0047, 0.0047, 0.0027, (62, 96, 112, FIX), "iris%d" % s, 12, 2)
        disc(x - s * 0.0006, 1.6341, 0.0022, 0.0022, 0.0034, (12, 10, 10, FIX), "pupil%d" % s, 10, 1)


def nails():
    v, t, col = source("Ногти рук")
    dv, dt, dn = decimated((v, t), 320)
    for f in dt:
        part = "l_fore" if dv[f][:, 0].mean() > 0 else "r_fore"
        g, gn = local(part, dv[f], dn[f])
        mesh(part).tri([("nail", int(k)) for k in f], g, gn, col)


# ------------------------------------------------------------------ surface detail
def vnoise(p, seed=0.0):
    """Smooth 3D value noise, 0..1."""
    i = np.floor(p)
    f = p - i
    f = f * f * (3 - 2 * f)

    def h(dx, dy, dz):
        q = i + (dx, dy, dz)
        return np.mod(np.sin(q @ np.array([127.1, 311.7, 74.7]) + seed) * 43758.5453, 1.0)

    x = f[:, 0]
    a = h(0, 0, 0) * (1 - x) + h(1, 0, 0) * x
    b = h(0, 1, 0) * (1 - x) + h(1, 1, 0) * x
    c = h(0, 0, 1) * (1 - x) + h(1, 0, 1) * x
    d = h(0, 1, 1) * (1 - x) + h(1, 1, 1) * x
    y, z = f[:, 1], f[:, 2]
    return (a * (1 - y) + b * y) * (1 - z) + (c * (1 - y) + d * y) * z


def concavity(v, t, n):
    """Positive in grooves, negative on ridges."""
    acc, cnt, length = np.zeros_like(v), np.zeros(len(v)), np.zeros(len(v))
    for a, b in ((0, 1), (1, 2), (2, 0)):
        i, j = t[:, a], t[:, b]
        d = v[j] - v[i]
        le = np.linalg.norm(d, axis=1)
        np.add.at(acc, i, d)
        np.add.at(acc, j, -d)
        for k in (i, j):
            np.add.at(length, k, le)
            np.add.at(cnt, k, 1)
    cnt = np.maximum(cnt, 1)
    return np.einsum("ij,ij->i", acc / cnt[:, None], n) / np.maximum(length / cnt, 1e-6)


def kind_of(name):
    if name.startswith("Двенадцатиперстная"):          # has "вен" inside, but it is bowel
        return "gut"
    for kind, words in (("teeth", ("Зубы",)), ("gristle", ("хрящ", "диски", "Трахея", "бронх", "Надгортанник")),
                        ("vessel", ("артери", "Артери", "вен", "Вен", "Аорта", "ствол", "Ствол б", "нерв", "Нерв", "сплетени", "проток", "Проток", "пазухи", "синус", "Конский", "корешки", "Симпатические")),
                        ("brain", ("полушарие", "Мозжечок", "Ствол мозга", "Спинной мозг")),
                        ("bone", ("ость", "ости", "Череп", "Рёбра", "Позвонки", "Грудина", "Ключица", "Лопатка", "Крестец", "Копчик", "Надколенник", "челюсть")),
                        ("lung", ("лёгкое",)), ("gut", ("кишк", "Желудок", "Брыжейка", "Пищевод", "Аппендикс", "Мочевой", "сфинктер")),
                        ("heart", ("Сердце",)), ("solid", ("Печень", "Селезёнка", "почка", "Поджелудочная", "Желчный", "железа", "Тимус", "Диафрагма", "Язык"))):
        if any(w in name for w in words):
            return kind
    return "other"


def blend(col, other, amount):
    return col + (np.array(other, float) - col) * np.clip(amount, 0, 1)[:, None]


def surface(name, v, t, n, base):
    """A colour for every vertex: grooves darken, ridges catch light, and each tissue gets its own grain."""
    kind = kind_of(name)
    col = np.tile(np.array(base[:3], float), (len(v), 1))
    big, fine = vnoise(v * 48, 1.7), vnoise(v * 135, 7.3)
    groove = concavity(v, t, n)
    lines = 1.0 - np.clip(np.abs(vnoise(v * 75, 11.0) * 2 - 1) / 0.13, 0, 1)      # thin winding veins
    if kind == "bone":
        col *= (0.90 + 0.16 * big + 0.07 * fine)[:, None]
        col = blend(col, (188, 146, 96), (vnoise(v * 24, 3.1) - 0.55) * 1.6)
        col = blend(col, (140, 40, 36), (vnoise(v * 60, 5.5) - 0.72) * 2.2)        # traces of blood
    elif kind == "teeth":
        col *= (0.95 + 0.1 * fine)[:, None]
    elif kind == "brain":
        col *= (0.90 + 0.18 * big)[:, None]
        col = blend(col, (158, 44, 58), lines * 0.75)
        groove = groove * 1.6
    elif kind == "lung":
        col *= (0.90 + 0.2 * big)[:, None]
        col = blend(col, (118, 100, 128), (vnoise(v * 90, 9.0) - 0.52) * 2.2)
        col = blend(col, (150, 60, 70), lines * 0.4)
    elif kind == "gut":
        col *= (0.91 + 0.17 * big)[:, None]
        col = blend(col, (168, 46, 54), lines * 0.65)
        col = blend(col, (232, 188, 140), (vnoise(v * 38, 2.2) - 0.66) * 1.8)
    elif kind == "heart":
        col *= (0.85 + 0.3 * big)[:, None]
        col = blend(col, (214, 168, 92), (vnoise(v * 34, 4.4) - 0.55) * 3.0)      # fat
        col = blend(col, (96, 12, 20), lines * 0.5)
    elif kind == "solid":
        col *= (0.84 + 0.24 * big + 0.1 * fine)[:, None]
        col = blend(col, (60, 8, 12), lines * 0.3)
    elif kind == "vessel":
        col *= (0.93 + 0.14 * fine)[:, None]
    else:
        col *= (0.90 + 0.18 * big)[:, None]
    deep = 0.45 if kind in ("vessel", "teeth") else 0.85
    col *= (1.0 - deep * np.clip(groove, 0, 0.5) + 0.3 * np.clip(-groove, 0, 0.45))[:, None]
    out = np.full((len(v), 4), FIX, np.uint8)
    out[:, :3] = np.clip(col, 0, 255)
    return [tuple(int(x) for x in c) for c in out]


# ------------------------------------------------------------------ insides
DETAIL = 0.85                  # one knob for all the budgets below
INSIDE = []


def inside(name, tris, part=None):
    INSIDE.append((name, tris, part))


def pair(pattern, words, tris, part=None):
    """The left and the right one. part may hold {} for l_ / r_."""
    for word, pre in zip(words, ("l_", "r_")):
        inside(pattern.format(word), tris, None if part is None else part.format(pre))


SL, LV, LY, L1, L2 = ("слева", "справа"), ("левая", "правая"), ("левой", "правой"), ("Левый", "Правый"), ("Левая", "Правая")
# head and neck
for name, tris in (("Череп", 8000), ("Левое полушарие мозга", 3800), ("Правое полушарие мозга", 3800), ("Мозжечок", 1900),
                   ("Ствол мозга (средний, мост, продолговатый)", 500), ("Нижняя челюсть", 1300), ("Зубы верхние", 1200), ("Зубы нижние", 1200),
                   ("Язык", 600), ("Подъязычная кость", 200), ("Артерии мозга (виллизиев круг)", 500), ("Венозные синусы мозга", 300),
                   ("Носовые раковины", 300)):
    inside(name, tris, "head")
pair("{} глаз: склера", L1, 420, "head")
pair("{} глаз: радужка", L1, 240, "head")
pair("{} глаз: зрачок", L1, 80, "head")
for muscle in ("верхняя косая", "верхняя прямая", "латеральная прямая", "медиальная прямая", "нижняя косая", "нижняя прямая"):
    pair("Мышца глаза: " + muscle + " ({})", SL, 90, "head")
pair("II пара: зрительный нерв ({})", SL, 100, "head")
pair("Околоушная слюнная железа ({})", SL, 320, "head")
pair("Поднижнечелюстная слюнная железа ({})", SL, 260, "head")
pair("Наружная сонная артерия ({})", SL, 100, "head")
pair("Лицевая артерия ({})", SL, 80, "head")
pair("Общая сонная артерия ({})", SL, 140)
pair("Внутренняя яремная вена ({})", SL, 160)
for name, tris in (("Щитовидный хрящ (кадык)", 300), ("Щитовидная железа", 500), ("Глотка", 250), ("Пищевод", 600)):
    inside(name, tris)
# spine
for name, tris in (("Позвонки (24)", 7200), ("Межпозвоночные диски", 1800), ("Спинной мозг", 600), ("Спинномозговые корешки и ганглии", 1300),
                   ("Конский хвост", 500), ("Симпатические стволы", 500)):
    inside(name, tris)
# chest
for name, tris in (("Рёбра (12 пар)", 6400), ("Рёберные хрящи", 1200), ("Грудина", 500), ("Межрёберные артерии", 900), ("Межрёберные вены", 900),
                   ("Межрёберные нервы", 800), ("Сердце", 4600), ("Правая коронарная артерия", 300), ("Передняя межжелудочковая артерия", 300),
                   ("Огибающая артерия", 260), ("Большая вена сердца", 300), ("Венечный синус", 150), ("Краевая ветвь", 150), ("Диагональная ветвь", 150),
                   ("Трахея", 1200), ("Левый главный бронх", 300), ("Правый главный бронх", 300), ("Тимус (вилочковая железа)", 500),
                   ("Диафрагма", 1800), ("Верхняя полая вена", 250), ("Лёгочный ствол", 250), ("Левая лёгочная артерия", 120),
                   ("Правая лёгочная артерия", 140), ("Лёгочные вены", 350), ("Плечеголовной ствол", 120)):
    inside(name, tris, "chest")
for lobe in ("Левое лёгкое: верхняя доля", "Левое лёгкое: нижняя доля", "Правое лёгкое: верхняя доля", "Правое лёгкое: средняя доля", "Правое лёгкое: нижняя доля"):
    inside(lobe, 1600, "chest")
pair("Ключица {}", LV, 260, "chest")
pair("Лопатка {}", LV, 750, "chest")
pair("Плечеголовная вена ({})", SL, 100, "chest")
for name in ("Подключичная артерия ({})", "Подключичная вена ({})", "Диафрагмальный нерв ({})"):
    pair(name, SL, 140)
pair("X пара: блуждающий ({})", SL, 300)
pair("Плечевое сплетение ({})", SL, 320)
inside("Аорта", 1200)
inside("Нижняя полая вена", 450)
# belly
for name, tris in (("Печень: правая доля", 3200), ("Печень: левая доля", 1300), ("Желудок", 2800), ("Пилорический сфинктер", 150), ("Селезёнка", 1200),
                   ("Поджелудочная железа", 1700), ("Правая почка", 1200), ("Левая почка", 1200), ("Правый надпочечник", 300), ("Левый надпочечник", 300),
                   ("Желчный пузырь", 500), ("Желчные протоки", 150), ("Воротная вена и притоки", 300), ("Печёночная артерия", 80),
                   ("Селезёночная артерия", 130), ("Желудочные артерии", 150), ("Чревный ствол", 64), ("Двенадцатиперстная кишка", 700)):
    inside(name, tris, "abdomen")
pair("Почечная артерия ({})", SL, 80, "abdomen")
pair("Почечная вена ({})", SL, 90, "abdomen")
pair("Лоханка и мочеточник ({})", SL, 260)
for name, tris in (("Ободочная кишка", 3200), ("Ленты ободочной кишки", 1200), ("Тощая кишка", 3200), ("Подвздошная кишка", 3600), ("Брыжейка", 500),
                   ("Слепая кишка", 200), ("Аппендикс", 220), ("Верхняя брыжеечная артерия", 450), ("Нижняя брыжеечная артерия", 300)):
    inside(name, tris)
# hips
pair("Тазовая кость {}", LV, 1900, "pelvis")
for name, tris in (("Крестец", 1600), ("Копчик", 112), ("Мочевой пузырь", 900), ("Прямая кишка", 300)):
    inside(name, tris, "pelvis")
pair("Подвздошная артерия ({})", SL, 250)
pair("Подвздошная вена ({})", SL, 250)
# arms
pair("Плечевая кость {}", LV, 900, "{}upper")
pair("Плечевая артерия ({})", SL, 160, "{}upper")
pair("Плечевая вена ({})", SL, 220, "{}upper")
for name in ("Срединный нерв ({})", "Локтевой нерв ({})", "Лучевой нерв ({})", "Латеральная подкожная вена руки ({})"):
    pair(name, SL, 250)
pair("Локтевая кость {}", LV, 620, "{}fore")
pair("Лучевая кость {}", LV, 580, "{}fore")
pair("Кости кисти {}", LY, 2200, "{}fore")
pair("Лучевая артерия ({})", SL, 150, "{}fore")
pair("Локтевая артерия ({})", SL, 150, "{}fore")
pair("Вены кисти ({})", SL, 180, "{}fore")
inside("Пальцевые артерии (левая рука)", 320, "l_fore")
inside("Пальцевые артерии (правая рука)", 320, "r_fore")
# legs
pair("Бедренная кость {}", LV, 1700, "{}thigh")
pair("Бедренная артерия ({})", SL, 220, "{}thigh")
pair("Бедренная вена ({})", SL, 260, "{}thigh")
pair("Седалищный нерв ({})", SL, 300, "{}thigh")
pair("Бедренный нерв ({})", SL, 280, "{}thigh")
pair("Большая подкожная вена ноги ({})", SL, 260)
pair("Большеберцовая кость {}", LV, 1200, "{}shin")
pair("Малоберцовая кость {}", LV, 600, "{}shin")
pair("Надколенник {}", LV, 220, "{}shin")
pair("Кости стопы {}", LY, 1500, "{}shin")
pair("Большеберцовый нерв ({})", SL, 220, "{}shin")
pair("Малоберцовый нерв ({})", SL, 150, "{}shin")
pair("Задняя большеберцовая артерия ({})", SL, 160, "{}shin")
pair("Передняя большеберцовая артерия ({})", SL, 150, "{}shin")
LEG_VESSELS = ("Большая подкожная",)


def sutures(v, t):
    """Thin dark zigzag seams where the plates of the skull meet, laid on the given skull mesh."""
    bvh = BVHTree.FromPolygons([Vector(p) for p in v], [tuple(int(i) for i in f) for f in t])
    bv, _, _ = source("Левое полушарие мозга")
    c = Vector((0.0, float(bv[:, 1].min() + bv[:, 1].max()) / 2, float(bv[:, 2].min() + bv[:, 2].max()) / 2))
    rng = np.random.default_rng(5)

    def curve(dirs):
        pts, nrm = [], []
        for d in dirs:
            d = Vector(d).normalized()
            hit, no, _, _ = bvh.ray_cast(c + d * 0.3, -d)
            if hit is None:
                continue
            pts.append(np.array(hit))
            nrm.append(np.array(no if no.dot(d) > 0 else -no))
        return pts, nrm

    k = np.linspace(0.0, 1.0, 46)
    lines = [[(math.sin(a), -0.30, math.cos(a)) for a in np.linspace(-1.2, 1.2, 60)],                  # coronal
             [(0.0, math.sin(a), math.cos(a)) for a in np.linspace(-0.29, 1.05, 40)],                  # sagittal
             [(u * 0.82, 0.87 - 0.12 * u * u, 0.50 - 0.62 * abs(u)) for u in np.linspace(-1, 1, 56)]]  # lambdoid
    for s in (1, -1):                                                                                # squamosal
        lines.append([(s, -0.34 + 0.95 * u, -0.08 + 0.30 * math.sin(math.pi * u)) for u in k])
    verts, tris, norms = [], [], []
    for dirs in lines:
        pts, nrm = curve(dirs)
        zig = []
        for j, (p, n) in enumerate(zip(pts, nrm)):
            along = pts[min(j + 1, len(pts) - 1)] - pts[max(j - 1, 0)]
            across = np.cross(n, along)
            across /= max(np.linalg.norm(across), 1e-9)
            zig.append(p + across * ((1 if j % 2 else -1) * 0.0009 + rng.uniform(-0.0006, 0.0006)) + n * 0.0007)
        for j in range(len(zig) - 1):
            a, b, na, nb = zig[j], zig[j + 1], nrm[j], nrm[j + 1]
            if np.linalg.norm(b - a) > 0.02:
                continue
            wide = np.cross(na, b - a)
            wide *= 0.00055 / max(np.linalg.norm(wide), 1e-9)
            base = len(verts)
            verts += [a - wide, a + wide, b + wide, b - wide]
            norms += [na, na, nb, nb]
            for f in ((0, 1, 2), (0, 2, 3)):
                f = [base + q for q in f]
                if np.cross(verts[f[1]] - verts[f[0]], verts[f[2]] - verts[f[0]]) @ na < 0:
                    f = [f[0], f[2], f[1]]
                tris.append(f)
    return np.array(verts), np.array(tris), np.array(norms)


SUTURE = (96, 62, 46, FIX)


def shorten(v, t, n, cols, longest=0.05):
    """Splits long thin triangles, so that what belongs to one part really ends near its joint."""
    v, n, cols = list(v), list(n), list(cols)
    todo, done, mids = [tuple(int(k) for k in f) for f in t], [], {}
    while todo:
        f = todo.pop()
        edges = [np.linalg.norm(v[f[k]] - v[f[(k + 1) % 3]]) for k in range(3)]
        k = int(np.argmax(edges))
        if edges[k] <= longest:
            done.append(f)
            continue
        a, b, c = f[k], f[(k + 1) % 3], f[(k + 2) % 3]
        key = (min(a, b), max(a, b))
        if key not in mids:
            mids[key] = len(v)
            v.append((v[a] + v[b]) / 2)
            nn = n[a] + n[b]
            n.append(nn / max(np.linalg.norm(nn), 1e-9))
            cols.append(tuple((x + y) // 2 for x, y in zip(cols[a], cols[b])))
        m = mids[key]
        todo += [(a, m, c), (m, b, c)]
    return np.array(v), np.array(done), np.array(n), cols


LIMBS = ("upper", "fore", "thigh", "shin")


def build_insides():
    for name, tris, part in INSIDE:
        v, t, col = source(name)
        dv, dt, dn = decimated((v, t), int(tris * DETAIL))
        cols = surface(name, dv, dt, dn, col)
        if name == "Череп":
            sv, st, sn = sutures(dv, dt)
            g, gn = local("head", sv, sn)
            mesh("in_head").add(g, st, gn, SUTURE, "suture")
        dv, dt, dn, cols = shorten(dv, dt, dn, cols)
        # a vessel or nerve running along a limb is shared out level by level, so it never crosses a joint
        along = part is not None and part.endswith(LIMBS) and kind_of(name) == "vessel"
        split = {}
        for f in dt:
            where = None if along else part
            if where is None:
                where = region(dv[f].mean(0))
                if where.endswith("thigh") and not (along or name.startswith(LEG_VESSELS)):
                    where = "pelvis"
            split.setdefault(where, []).append(f)
        for where, faces in split.items():
            g, gn = local(where, dv, dn)
            mesh("in_" + where).shaded(g, faces, gn, cols, name)


# ------------------------------------------------------------------ loose organs for the gore
def chunk(key, parts):
    """parts: [(object, triangles)] -> one mesh centred on the origin."""
    got = [(decimated(source(name)[:2], tris), source(name)[2], name) for name, tris in parts]
    every = np.concatenate([g[0][0] for g in got])
    centre = (every.min(0) + every.max(0)) / 2
    for (v, t, n), col, name in got:
        mesh(key).shaded(to_godot(v - centre), t, to_godot(n), surface(name, v, t, n, col), name)


def build_chunks():
    chunk("heart", [("Сердце", 2400), ("Правая коронарная артерия", 200), ("Передняя межжелудочковая артерия", 200), ("Огибающая артерия", 160)])
    chunk("liver", [("Печень: правая доля", 1300), ("Печень: левая доля", 600), ("Желчный пузырь", 250)])
    chunk("lung", [("Левое лёгкое: верхняя доля", 900), ("Левое лёгкое: нижняя доля", 900)])
    chunk("stomach", [("Желудок", 1500)])
    chunk("kidney", [("Левая почка", 700), ("Левый надпочечник", 150)])
    chunk("brain", [("Левое полушарие мозга", 2200), ("Правое полушарие мозга", 2200), ("Мозжечок", 900), ("Ствол мозга (средний, мост, продолговатый)", 250)])
    chunk("guts", [("Тощая кишка", 2600)])
    chunk("bone", [("Плечевая кость правая", 600)])
    chunk("eye", [("Левый глаз: склера", 300), ("Левый глаз: радужка", 160), ("Левый глаз: зрачок", 60)])
    chunk("skull", [("Череп", 1100), ("Нижняя челюсть", 220)])                  # whole, lies about in the dungeon
    skull_pieces()


def skull_pieces():
    v, t, col = source("Череп")
    dv, dt, dn = decimated((v, t), 4200)
    cols = surface("Череп", dv, dt, dn, col)
    mid = (dv.min(0) + dv.max(0)) / 2
    rel = dv[dt].mean(1) - mid
    pieces = {"skull_a": (rel[:, 2] > 0.022),                                   # the dome
              "skull_b": (rel[:, 2] <= 0.022) & (rel[:, 1] > 0.0),              # the back
              "skull_c": (rel[:, 2] <= 0.022) & (rel[:, 1] <= 0.0) & (rel[:, 0] > 0),
              "skull_d": (rel[:, 2] <= 0.022) & (rel[:, 1] <= 0.0) & (rel[:, 0] <= 0)}
    for key, which in pieces.items():
        faces = dt[which]
        used = np.unique(faces)
        centre = (dv[used].min(0) + dv[used].max(0)) / 2
        mesh(key).shaded(to_godot(dv - centre), faces, to_godot(dn), cols, key)
        sv, st, sn = sutures(dv, dt)
        at = sv[st].mean(1) - mid
        own = {"skull_a": at[:, 2] > 0.022, "skull_b": (at[:, 2] <= 0.022) & (at[:, 1] > 0.0),
               "skull_c": (at[:, 2] <= 0.022) & (at[:, 1] <= 0.0) & (at[:, 0] > 0),
               "skull_d": (at[:, 2] <= 0.022) & (at[:, 1] <= 0.0) & (at[:, 0] <= 0)}[key]
        mesh(key).add(to_godot(sv - centre), st[own], to_godot(sn), SUTURE, "suture")
    jv, jt, jcol = source("Нижняя челюсть")
    jv, jt, jn = decimated((jv, jt), 900)
    mesh("jaw").shaded(to_godot(jv - (jv.min(0) + jv.max(0)) / 2), jt, to_godot(jn), surface("челюсть", jv, jt, jn, jcol), "jaw")


# ------------------------------------------------------------------ the player's right arm
def rx(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[1, 0, 0], [0, c, -s], [0, s, c]], float)


def rz(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]], float)


def build_player():
    """upper: along -Z, +Y outwards. fore: along -Z, +Y thumb side, palm -X.
    palm: origin at the wrist, fingers -Z, thumb +Y."""
    R_hand = rx(math.pi / 2)
    R_upper = rz(math.pi / 2) @ rx(math.pi / 2)
    wrist = V(0, -FORE_LEN, 0)

    def copy(src_key, dst_key, R, shift, keep, recolour=None):
        m = meshes[src_key]
        p = (np.array(m.p) - shift) @ R.T
        n = np.array(m.n) @ R.T
        out = mesh(dst_key)
        tag = {i: full[0][0] for full, i in m.index.items()}
        for t in range(0, len(m.i), 3):
            if tag[m.i[t]] not in ("skin", "nail"):
                continue        # joint fillers of the people are not needed here
            f = [m.i[t], m.i[t + 2], m.i[t + 1]]        # back to counter-clockwise
            src = np.array(m.p)[f]
            if not keep(src.mean(0)):
                continue
            col = m.c[f[0]]
            out.tri([(src_key, k) for k in f], p[f], n[f], recolour(col) if recolour else col)

    zero = V(0, 0, 0)
    skinny = lambda col: col
    copy("r_upper", "upper", R_upper, zero, lambda c: True, skinny)
    copy("r_fore", "fore", R_hand, zero, lambda c: c[1] > -FORE_LEN - 0.004)
    copy("r_fore", "palm", R_hand, wrist, lambda c: c[1] <= -FORE_LEN + 0.012)

    # the player sees these from every side: fill the joints and close the open shoulder
    add_ball("fore", V(0, 0, 0), 0.036, WHITE_SKIN)
    add_ball("palm", V(0, 0, 0.002), 0.019, WHITE_SKIN)
    close_end("upper", WHITE_SHIRT)

    # finger bones in the palm's space: knuckle and tip, index finger first, thumb last
    FINGERS = [(0.030, 0.072), (0.010, 0.082), (-0.010, 0.075), (-0.029, 0.058)]
    axes = []
    for off, ln in FINGERS:
        axes.append((V(0.301 + off * 0.95, -0.002, 0.806), V(0.303 + off * 1.12, -0.003, 0.785 - ln - 0.008)))
    axes.append((V(0.318, -0.003, 0.848), V(0.365, -0.015, 0.762)))
    out = []
    for a, b in axes:
        pts = local("r_fore", np.array([side(a, -1), side(b, -1)]))
        out.append(((pts - wrist) @ R_hand.T).round(4).tolist())
    extra["fingers"] = out


def add_ball(key, at, r, col):
    ball = bmesh.new()
    bmesh.ops.create_icosphere(ball, subdivisions=2, radius=r)
    bmesh.ops.triangulate(ball, faces=ball.faces)
    ball.normal_update()
    ball.verts.index_update()
    v = np.array([p.co for p in ball.verts], float) + at
    n = np.array([p.normal for p in ball.verts], float)
    for f in ball.faces:
        ids = [p.index for p in f.verts]
        mesh(key).tri([("cap" + key, k) for k in ids], v[ids], n[ids], col)
    ball.free()


def close_end(key, col):
    """Fans over the open edge at the near (+Z) end of a limb."""
    m = mesh(key)
    point = lambda k: tuple(np.round(m.p[k], 4))
    edges = {}
    for t in range(0, len(m.i), 3):
        a, b, c = m.i[t:t + 3]
        for e in ((a, b), (b, c), (c, a)):
            edges[(point(e[0]), point(e[1]))] = e
    rim = [e for k, e in edges.items() if (k[1], k[0]) not in edges and m.p[e[0]][2] > -0.14]
    centre = np.mean([m.p[e[0]] for e in rim], 0)
    hub = len(m.p)
    m.p.append(centre)
    m.n.append(V(0, 0, 1))
    m.c.append(col)
    for a, b in rim:
        base = len(m.p)
        for k in (b, a):
            m.p.append(m.p[k])
            m.n.append(V(0, 0, 1))
            m.c.append(col)
        m.i.extend((base, base + 1, hub))
    print("closed", key, len(rim), "edges")


# ------------------------------------------------------------------ pack
def write():
    head, data = {}, bytearray()
    total = 0
    for key in sorted(meshes):
        m = meshes[key]
        if not m.i:
            continue
        entry = []
        for part in m.blob():
            entry.append([len(data), len(part)])
            data += part
        head[key] = entry
        total += len(m.i) // 3
        print("%-10s %6d tris %6d verts" % (key, len(m.i) // 3, len(m.p)))
    head["_extra"] = extra
    hb = json.dumps(head, separators=(",", ":")).encode()
    blob = struct.pack("<I", len(hb)) + hb + bytes(data)
    text = base64.b64encode(zlib.compress(blob, 9)).decode()
    for f in os.listdir(OUT):
        if f.startswith("anat_"):
            os.remove(os.path.join(OUT, f))
    size = 60000
    for k in range(0, len(text), size):
        with open(os.path.join(OUT, "anat_%02d.dat" % (k // size)), "w") as fh:
            fh.write(text[k:k + size])
    print("triangles", total, "files", (len(text) + size - 1) // size, "bytes", len(text))


bpy.ops.wm.read_factory_settings(use_empty=True)
build_people()
build_insides()
build_chunks()
build_player()
write()
