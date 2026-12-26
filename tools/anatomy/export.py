# executed inside build.py namespace
import json, struct

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "out")
os.makedirs(OUT, exist_ok=True)

# fit check: nothing may stick out of the skin
objs = [o for o in bpy.data.objects if o.type == "MESH"]
F = skin_field
bad = []
tris = 0
for o in objs:
    v = np.empty(len(o.data.vertices) * 3, np.float32)
    o.data.vertices.foreach_get("co", v)
    v = v.reshape(-1, 3)
    o.data.calc_loop_triangles()
    tris += len(o.data.loop_triangles)
    if o.name in ("Кожа", "Ногти рук", "Ногти ног", "Брови", "Ресницы", "Губы"):
        continue
    i = np.clip(np.round((v - F.lo) / F.res).astype(int), 0, np.array(F.d.shape) - 1)
    d = F.d[i[:, 0], i[:, 1], i[:, 2]]
    n = int((d > 0.0025).sum())
    if n:
        k = int(np.argmax(d))
        bad.append((n, o.name, [round(float(c), 3) for c in v[k]], round(float(d[k]), 4)))
print("objects", len(objs), "triangles", tris)
print("outside skin:", len(bad))
for b in sorted(bad, reverse=True)[:25]:
    print("  ", b)

import re
for o in objs:
    n = re.sub(r"\((левый|левая|левое) (верхняя|нижняя)\)", r"(слева, \2)", o.name)
    n = re.sub(r"\((правый|правая|правое) (верхняя|нижняя)\)", r"(справа, \2)", n)
    n = re.sub(r"\((левый|левая|левое)\)", "(слева)", n)
    n = re.sub(r"\((правый|правая|правое)\)", "(справа)", n)
    o.name = n; o.data.name = n
sc = bpy.context.scene
cam = bpy.data.cameras.new("Камера"); cam.type = "ORTHO"; cam.ortho_scale = 1.9
co = bpy.data.objects.new("Камера", cam); sc.collection.objects.link(co); sc.camera = co
co.location = (0, -3, 0.875); co.rotation_euler = (math.radians(90), 0, 0)
sc.render.resolution_x, sc.render.resolution_y = 1000, 1900
for nm, rot, en in [("Свет основной", (55, 0, -35), 2.4), ("Свет заполняющий", (70, 0, 55), 0.9), ("Свет задний", (60, 0, 165), 1.3)]:
    li = bpy.data.lights.new(nm, "SUN"); li.energy = en; li.angle = 0.2
    lo = bpy.data.objects.new(nm, li); sc.collection.objects.link(lo); lo.rotation_euler = [math.radians(a) for a in rot]
wo = bpy.data.worlds.new("Фон"); sc.world = wo; wo.use_nodes = True
bg = wo.node_tree.nodes["Background"]
bg.inputs["Color"].default_value = (0.05, 0.06, 0.08, 1); bg.inputs["Strength"].default_value = 1.0
bpy.ops.wm.save_as_mainfile(filepath=f"{OUT}/chelovek_anatomiya.blend", compress=True)
bpy.ops.export_scene.gltf(filepath=f"{OUT}/chelovek_anatomiya.glb", export_format="GLB", export_yup=True)

# compact data for the web viewer: int16 positions (0.06 mm), base64, one object per line
import base64
rows = []
for o in objs:
    me = o.data
    v = np.empty(len(me.vertices) * 3, np.float32)
    me.vertices.foreach_get("co", v)
    assert np.abs(v).max() / 0.00006 < 32767
    me.calc_loop_triangles()
    t = np.empty(len(me.loop_triangles) * 3, np.int32)
    me.loop_triangles.foreach_get("vertices", t)
    q = np.round(v / 0.00006).astype(np.int16)
    wide = len(me.vertices) > 65535
    mat = me.materials[0]
    rows.append(json.dumps({"n": o.name, "s": o.users_collection[0].name[3:], "c": mat["hex"], "a": round(mat["alpha"], 2), "w": int(wide),
                            "v": base64.b64encode(q.tobytes()).decode(), "i": base64.b64encode(t.astype(np.uint32 if wide else np.uint16).tobytes()).decode()},
                           ensure_ascii=False, separators=(",", ":")))
open(f"{OUT}/model.json", "w").write("[\n" + ",\n".join(rows) + "\n]\n")
print("viewer data", os.path.getsize(f"{OUT}/model.json") / 1e6, "MB")
