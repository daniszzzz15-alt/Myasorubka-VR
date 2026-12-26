class_name NpcBody
extends Node3D
## A body made of separate parts that can be shot, sliced anywhere along a limb, torn off and ragdolled.

const ORDER := ["pelvis", "abdomen", "chest", "head", "l_upper", "l_fore", "r_upper", "r_fore", "l_thigh", "l_shin", "r_thigh", "r_shin"]
const PARENTS := {"abdomen": "pelvis", "chest": "abdomen", "head": "chest", "l_upper": "chest", "l_fore": "l_upper", "r_upper": "chest",
	"r_fore": "r_upper", "l_thigh": "pelvis", "l_shin": "l_thigh", "r_thigh": "pelvis", "r_shin": "r_thigh"}
# joints of the anatomy model made in Blender
const OFFSETS := {"pelvis": Vector3(0, 0.935, 0.005), "abdomen": Vector3(0, 0.1, -0.002), "chest": Vector3(0, 0.145, 0),
	"head": Vector3(0, 0.315, 0.01), "l_upper": Vector3(-0.192, 0.218, 0.009), "r_upper": Vector3(0.192, 0.218, 0.009),
	"l_fore": Vector3(0, -0.283, 0), "r_fore": Vector3(0, -0.283, 0), "l_thigh": Vector3(-0.092, -0.03, 0.005),
	"r_thigh": Vector3(0.092, -0.03, 0.005), "l_shin": Vector3(-0.004, -0.405, -0.01), "r_shin": Vector3(0.004, -0.405, -0.01)}
# hit capsule of every part: from, to, radius
const CAPS := {"pelvis": [Vector3(-0.07, -0.02, 0), Vector3(0.07, -0.02, 0), 0.11], "abdomen": [Vector3(0, 0, 0), Vector3(0, 0.145, 0), 0.115],
	"chest": [Vector3(0, 0.05, 0), Vector3(0, 0.22, 0), 0.135], "head": [Vector3(0, 0.14, -0.01), Vector3(0, 0.18, -0.01), 0.09],
	"l_upper": [Vector3.ZERO, Vector3(0, -0.283, 0), 0.05], "r_upper": [Vector3.ZERO, Vector3(0, -0.283, 0), 0.05],
	"l_fore": [Vector3.ZERO, Vector3(0, -0.40, 0), 0.04], "r_fore": [Vector3.ZERO, Vector3(0, -0.40, 0), 0.04],
	"l_thigh": [Vector3.ZERO, Vector3(0, -0.405, 0), 0.075], "r_thigh": [Vector3.ZERO, Vector3(0, -0.405, 0), 0.075],
	"l_shin": [Vector3.ZERO, Vector3(0, -0.45, 0), 0.052], "r_shin": [Vector3.ZERO, Vector3(0, -0.45, 0), 0.052]}
# which damage tears the skin open, and how fast
const RIP := {"saw": 1.0, "pellet": 1.0, "explosion": 1.0, "cut": 0.6, "bullet": 0.4, "stab": 0.35}
const HP := {"pelvis": 200.0, "abdomen": 120.0, "chest": 190.0, "head": 70.0, "l_upper": 55.0, "r_upper": 55.0, "l_fore": 40.0, "r_fore": 40.0,
	"l_thigh": 85.0, "r_thigh": 85.0, "l_shin": 55.0, "r_shin": 55.0}
const MASS := {"pelvis": 10.0, "abdomen": 7.0, "chest": 13.0, "head": 5.0, "l_upper": 2.5, "r_upper": 2.5, "l_fore": 2.0, "r_fore": 2.0,
	"l_thigh": 7.0, "r_thigh": 7.0, "l_shin": 4.0, "r_shin": 4.0}
const SWING := {"abdomen": 0.35, "chest": 0.3, "head": 0.55, "l_upper": 1.35, "r_upper": 1.35, "l_fore": 1.1, "r_fore": 1.1,
	"l_thigh": 0.9, "r_thigh": 0.9, "l_shin": 0.9, "r_shin": 0.9}
# how much of the damage goes into breaking the part off
const BREAK := {"cut": 1.0, "stab": 0.45, "saw": 1.0, "bullet": 0.6, "pellet": 0.75, "blunt": 0.35, "explosion": 1.0}
const WOUND := {"cut": 0.07, "stab": 0.045, "saw": 0.085, "bullet": 0.05, "pellet": 0.042, "blunt": 0.048, "explosion": 0.11}


class Seg:
	extends RefCounted
	var base := ""
	var node: Node3D
	var mi: MeshInstance3D
	var arrays: Dictionary
	var mat: ShaderMaterial
	var hp := 50.0
	var a := Vector3.ZERO
	var b := Vector3.ZERO
	var r := 0.05
	var ga := Vector3.ZERO
	var gb := Vector3.ZERO
	var parent: Seg = null
	var body: RigidBody3D = null
	var shape: CollisionShape3D = null
	var joint: Joint3D = null
	var wounds: Array = []
	var holes: Array = []
	var gash := 0.0                       # damage collected towards the next hole
	var inner: MeshInstance3D = null      # skeleton and organs, shown once the part is opened
	var inner_arrays: Dictionary = {}
	var inner_key := ""
	var gone := false


var segs: Array[Seg] = []
var by_name := {}
var bodies: Array[RigidBody3D] = []
var dead := false
var bulk := 1.0
var bounds_c := Vector3.ZERO
var bounds_r := 2.0
var _inner_jobs: Array = []       # organs being sliced on a worker thread


func build_body(skin: Color, shirt: Color, pants: Color) -> void:
	var wide := Vector3(bulk, 1.0, bulk)
	for id in ORDER:
		var s := Seg.new()
		s.base = id
		s.node = Node3D.new()
		s.node.position = OFFSETS[id] * wide
		if PARENTS.has(id):
			s.parent = by_name[PARENTS[id]]
			s.parent.node.add_child(s.node)
		else:
			add_child(s.node)
		s.arrays = Models.arrays(id)
		s.mat = Mats.body(skin, shirt, pants)
		s.mi = _mesh_for(s, Models.mesh(id))
		s.inner_key = "in_" + id
		if Models.has(s.inner_key):
			s.inner_arrays = Models.arrays(s.inner_key)
		s.hp = HP[id] * (1.0 + (bulk - 1.0) * 2.5)
		s.a = CAPS[id][0] * wide
		s.b = CAPS[id][1] * wide
		s.r = CAPS[id][2] * bulk
		segs.append(s)
		by_name[id] = s


func _mesh_for(s: Seg, mesh: ArrayMesh) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = s.mat
	mi.scale = Vector3(bulk, 1.0, bulk)
	s.node.add_child(mi)
	return mi


## Shows the skeleton and organs of a part.
func expose(s: Seg) -> void:
	if s == null or s.gone or s.inner != null or s.inner_arrays.is_empty():
		return
	s.inner = _mesh_for(s, Models.mesh(s.inner_key) if s.inner_key != "" else Models.build(s.inner_arrays))
	s.inner.material_override = Mats.wet()
	s.inner.visibility_range_end = 9.0       # too small to make out further away


func _rip(s: Seg, local: Vector3, radius: float) -> void:
	expose(s)
	# the hit point lies on the capsule; the hole belongs on the skin itself
	var best := local
	var best_d := INF
	for p: Vector3 in s.arrays["v"]:
		var d := p.distance_squared_to(local)
		if d < best_d:
			best_d = d
			best = p
	local = best
	s.holes.append(Vector4(local.x, local.y, local.z, radius))
	if s.holes.size() > 4:
		s.holes.pop_front()
	Mats.set_holes(s.mat, s.holes)


func update_capsules() -> void:
	var sum := Vector3.ZERO
	var count := 0
	for s in segs:
		if s.gone:
			continue
		var xf := s.node.global_transform
		s.ga = xf * s.a
		s.gb = xf * s.b
		sum += s.ga
		count += 1
	if count == 0:
		bounds_r = 0.0
		return
	bounds_c = sum / count
	var far := 0.0
	for s in segs:
		if not s.gone:
			far = maxf(far, maxf(s.ga.distance_squared_to(bounds_c), s.gb.distance_squared_to(bounds_c)))
	bounds_r = sqrt(far) + 0.15


func far_from(p: Vector3, r: float) -> bool:
	var reach := bounds_r + r
	return p.distance_squared_to(bounds_c) > reach * reach


## The part within reach of a point, or null.
func nearest_seg(p: Vector3, reach: float) -> Seg:
	var best: Seg = null
	var best_d := reach
	for s in segs:
		if s.gone:
			continue
		var d := Geometry3D.get_closest_point_to_segment(p, s.ga, s.gb).distance_to(p) - s.r
		if d < best_d:
			best_d = d
			best = s
	return best


## Still joined to the pelvis.
func is_core(s: Seg) -> bool:
	var top := s
	while top.parent != null:
		top = top.parent
	return top == by_name.get("pelvis")


func descendants(s: Seg) -> Array:
	var out: Array = []
	var queue: Array = [s]
	while not queue.is_empty():
		var p: Seg = queue.pop_front()
		for c in segs:
			if c.parent == p and not c.gone:
				out.append(c)
				queue.append(c)
	return out


# ------------------------------------------------------------------ damage

func hit(s: Seg, point: Vector3, dir: Vector3, dmg: float, type: String, force := 1.0, effects := true) -> void:
	if s.gone:
		return
	# move the point onto the skin
	var axis := Geometry3D.get_closest_point_to_segment(point, s.ga, s.gb)
	var off := point - axis
	if off.length() < s.r * 0.85:
		var out := off.normalized() if off.length() > 0.008 else -dir
		point = axis + out * s.r * 0.85
	if effects:
		if type != "blunt" or randf() < 0.45:
			_wound(s, s.mi.to_local(point), WOUND[type])
		G.gore.blood(point, dir, 0.3 if type == "blunt" else 1.0)
		if type == "cut" or type == "saw":
			G.gore.blood(point, -dir, 0.6)
	if effects and G.gore_level >= 2 and s.base != "head" and RIP.has(type):
		s.gash += dmg * RIP[type]
		if s.gash >= 42.0:
			s.gash = 0.0
			_rip(s, s.mi.to_local(point), randf_range(0.066, 0.086) * (1.0 if s.r > 0.07 else 0.6))
			G.gore.scatter(point, 2, 1.3)
	_hurt(s, dir, dmg, type, force)
	s.hp -= dmg * (0.9 if type == "blunt" and s.base == "head" else BREAK[type])
	if s.hp <= 0.0:
		s.hp = HP[s.base] * 0.55
		_break(s, point, dir, dmg, type)
	_after_hit(s, point, dir, force)


func _wound(s: Seg, local: Vector3, radius: float) -> void:
	s.wounds.append(Vector4(local.x, local.y, local.z, radius))
	if s.wounds.size() > 8:
		s.wounds.pop_front()
	Mats.set_wounds(s.mat, s.wounds)


func _break(s: Seg, point: Vector3, dir: Vector3, dmg: float, type: String) -> void:
	var local := s.node.to_local(point)
	var sharp := type == "cut" or type == "saw" or type == "stab"
	match s.base:
		"head":
			if sharp and s.parent != null:
				sever(s, dir * 2.0 + Vector3(0, 3, 0))
				G.sfx.play("slash", point, 3.0)
			elif type != "bullet" or dmg >= 55.0:
				burst_head(s, dir)
			elif s.parent != null:
				sever(s, dir * 3.0 + Vector3(0, 2, 0))
		"pelvis":
			if type == "explosion":
				sever(by_name["l_thigh"], dir * 8.0)
				sever(by_name["r_thigh"], dir * 8.0)
		"abdomen":
			if sharp or type == "explosion":
				if cut_through(s, clampf(local.y, 0.04, 0.13), dir * 7.0) != null:
					G.gore.guts(point, dir)
		"chest":
			if (sharp or type == "explosion") and s.parent != null:
				sever(s, dir * 6.0)
				G.gore.guts(point, dir)
		_:
			var top := maxf(s.a.y, s.b.y)
			var bottom := minf(s.a.y, s.b.y)
			var long := top - bottom > 0.17
			if sharp and long and local.y < top - 0.06:
				cut_through(s, clampf(local.y, bottom + 0.07, top - 0.07), dir * 3.0)
			elif s.parent != null:
				sever(s, dir * 3.0)
			elif long:
				cut_through(s, (top + bottom) * 0.5, dir * 3.0)


func _add_stump(node: Node3D, pos: Vector3, normal: Vector3, radii: Vector2, hollow := false) -> void:
	_stump_at(node, Transform3D(Models.up_basis(normal.normalized()), pos), radii, hollow)


func _stump_at(node: Node3D, xf: Transform3D, radii: Vector2, hollow := false) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = Models.stump(radii.x, radii.y, true, randi() % 4, hollow)
	mi.material_override = Mats.solid()
	node.add_child(mi)
	mi.transform = xf


## The plane of a joint's opening as measured on the model: +Y looks from the parent into the part.
func _seam(info: Dictionary, flip := false) -> Transform3D:
	var u := Vector3(info.u[0], info.u[1], info.u[2])
	var n := Vector3(info.n[0], info.n[1], info.n[2]) * (-1.0 if flip else 1.0)
	return Transform3D(Basis(u, n, u.cross(n)).orthonormalized(), Vector3(info.c[0], info.c[1], info.c[2]) * Vector3(bulk, 1.0, bulk))


func _gush(at: Vector3, out: Vector3) -> void:
	G.gore.blood(at, out, 1.0)
	G.gore.blood(at, -out, 1.0)
	G.gore.scatter(at, 3, 1.5)
	G.sfx.play("crunch", at, 0.0)
	G.sfx.play("splat2", at, 1.0)


## Takes the part off at its joint, together with everything hanging from it.
func sever(s: Seg, impulse := Vector3.ZERO) -> void:
	if s.gone or s.parent == null:
		return
	var p := s.parent
	var seam: Dictionary = Models.extra.seams[s.base]
	var torso := s.base == "chest" or s.base == "abdomen"
	var radii := Vector2(seam.r[0], seam.r[1]) * bulk
	var on_parent := _seam(seam.parent)
	var on_part := _seam(seam.own, true)
	expose(p)
	expose(s)
	_stump_at(p.node, on_parent, radii, torso)
	_stump_at(s.node, on_part, radii, torso)
	G.gore.spurt(p.node, on_parent.origin, on_parent.basis.y, 5.0)
	G.gore.spurt(s.node, on_part.origin, on_part.basis.y, 1.6)
	_gush(s.node.global_position, (p.node.global_basis.orthonormalized() * on_parent.basis.y).normalized())
	_detach(s, impulse)


## Slices a part across at height y (in its own space). Returns the piece that came off.
func cut_through(s: Seg, y: float, impulse := Vector3.ZERO) -> Seg:
	_finish_cuts(true)
	var limb := s.b.y < s.a.y
	var keep := Models.cut(s.arrays, y, limb)
	var off := Models.cut(s.arrays, y, not limb)
	if keep.is_empty() or off.is_empty():
		return null
	var keep_c: Vector2 = keep.center * bulk
	var off_c: Vector2 = off.center * bulk
	var d := Seg.new()
	d.base = s.base
	d.node = Node3D.new()
	s.node.add_child(d.node)
	d.arrays = off.arr
	d.mat = s.mat.duplicate()
	d.wounds = s.wounds.duplicate()
	d.holes = s.holes.duplicate()
	d.mi = _mesh_for(d, Models.build(off.arr))
	if not s.inner_arrays.is_empty():
		_cut_inside(s, d, y, limb)
	d.hp = HP[s.base] * 0.6
	d.a = Vector3(off_c.x, y, off_c.y)
	d.b = s.b
	d.r = s.r
	d.body = s.body
	d.parent = s
	segs.append(d)
	s.arrays = keep.arr
	s.mi.mesh = Models.build(keep.arr)
	s.b = Vector3(keep_c.x, y, keep_c.y)
	for c in segs:
		if c == d or c.parent != s or c.gone:
			continue
		var cy: float = OFFSETS[c.base].y
		if (cy < y) if limb else (cy > y):
			c.parent = d
			if c.body == s.body:
				c.node.reparent(d.node)
	var n := Vector3.DOWN if limb else Vector3.UP
	var torso := s.base == "abdomen"
	var keep_r: Vector2 = keep.radii * bulk if torso else Vector2.ONE * keep.radius * bulk
	var off_r: Vector2 = off.radii * bulk if torso else Vector2.ONE * off.radius * bulk
	_add_stump(s.node, Vector3(keep_c.x, y, keep_c.y), n, keep_r, torso)
	_add_stump(d.node, Vector3(off_c.x, y, off_c.y), -n, off_r, torso)
	var at := s.node.global_transform * Vector3(keep_c.x, y, keep_c.y)
	var out := s.node.global_basis.orthonormalized() * n
	d.ga = d.node.global_transform * d.a
	d.gb = d.node.global_transform * d.b
	G.gore.spurt(s.node, Vector3(keep_c.x, y, keep_c.y), n, 5.0)
	_gush(at, out)
	_detach(d, impulse)
	return d


## Organs are big meshes: they are sliced on another thread and appear a moment later.
func _cut_inside(s: Seg, d: Seg, y: float, limb: bool) -> void:
	var whole := s.inner_arrays
	s.inner_arrays = {}
	s.inner_key = ""
	if s.inner != null:
		s.inner.queue_free()
		s.inner = null
	var out := {}
	var job := WorkerThreadPool.add_task(func() -> void:
		out["keep"] = Models.cut(whole, y, limb, true)
		out["off"] = Models.cut(whole, y, not limb, true))
	_inner_jobs.append([job, s, d, out])
	set_process(true)


func _finish_cuts(wait: bool) -> void:
	for i in range(_inner_jobs.size() - 1, -1, -1):
		var j: Array = _inner_jobs[i]
		if not wait and not WorkerThreadPool.is_task_completed(j[0]):
			continue
		WorkerThreadPool.wait_for_task_completion(j[0])
		_inner_jobs.remove_at(i)
		j[1].inner_arrays = j[3].keep.get("arr", {})
		j[2].inner_arrays = j[3].off.get("arr", {})
		expose(j[1])
		expose(j[2])
	set_process(not _inner_jobs.is_empty())


func _process(_dt: float) -> void:
	_finish_cuts(false)


func _exit_tree() -> void:
	for j in _inner_jobs:
		WorkerThreadPool.wait_for_task_completion(j[0])
	_inner_jobs.clear()


func _detach(s: Seg, impulse: Vector3) -> void:
	var p := s.parent
	var was_core := is_core(s)
	var group: Array = [s]
	group.append_array(descendants(s))
	if s.joint != null:
		s.joint.queue_free()
		s.joint = null
	var old := s.body
	s.parent = null
	if old == null or old == p.body:
		var rb := _new_body(s.node.global_transform)
		s.node.reparent(rb)
		var mass := 0.0
		for g in group:
			if g.body == old:
				_drop_shape(g)
				g.body = rb
				_add_shape(rb, g)
				mass += MASS[g.base]
		rb.mass = maxf(1.0, mass)
		for g in group:
			if g != s and g.joint != null and g.parent.body == rb and g.body != rb:
				g.joint.queue_free()
				g.joint = _make_joint(g.parent, g)
		rb.apply_central_impulse(impulse * minf(1.0, rb.mass / 4.0))
		rb.apply_torque_impulse(Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 0.15 * rb.mass)
	else:
		old.sleeping = false
		old.apply_central_impulse(impulse)
	if was_core:
		_lost(group)


func burst_head(s: Seg, dir: Vector3) -> void:
	if s.gone:
		return
	var p := s.parent
	var center := s.node.global_transform * ((s.a + s.b) * 0.5)
	var was_core := is_core(s)
	s.gone = true
	s.parent = null
	if s.joint != null:
		s.joint.queue_free()
		s.joint = null
	_drop_shape(s)
	G.gore.head_burst(center, dir)
	if p != null:
		var on_neck := _seam(Models.extra.seams.head.parent)
		expose(p)
		_stump_at(p.node, on_neck, Vector2(0.056, 0.056) * bulk)
		G.gore.spurt(p.node, on_neck.origin, on_neck.basis.y, 6.0)
	if s.body != null and (p == null or s.body != p.body):
		bodies.erase(s.body)
		s.body.queue_free()
		s.body = null
	else:
		s.node.visible = false
	if was_core:
		_lost([s])


# ------------------------------------------------------------------ physics bodies

func _new_body(xf: Transform3D) -> RigidBody3D:
	var rb := RigidBody3D.new()
	rb.collision_layer = 2
	rb.collision_mask = 1
	rb.angular_damp = 2.5
	rb.linear_damp = 0.2
	G.main.debris.add_child(rb)
	rb.global_transform = xf.orthonormalized()
	bodies.append(rb)
	return rb


func _add_shape(rb: RigidBody3D, g: Seg) -> void:
	var sh := CapsuleShape3D.new()
	var v := g.b - g.a
	sh.radius = g.r * 0.9
	sh.height = v.length() + 2.0 * sh.radius
	var cs := CollisionShape3D.new()
	cs.shape = sh
	rb.add_child(cs)
	var y := v.normalized() if v.length() > 0.01 else Vector3.UP
	cs.global_transform = g.node.global_transform.orthonormalized() * Transform3D(Models.up_basis(y), (g.a + g.b) * 0.5)
	g.shape = cs


func _drop_shape(g: Seg) -> void:
	if g.shape != null and is_instance_valid(g.shape):
		var old := g.shape.get_parent()
		if old != null:
			old.remove_child(g.shape)
		g.shape.queue_free()
	g.shape = null


func _make_joint(p: Seg, c: Seg) -> Joint3D:
	var j := ConeTwistJoint3D.new()
	G.main.debris.add_child(j)
	var at := c.node.global_position
	var bone := c.node.global_transform * ((c.a + c.b) * 0.5) - at
	if bone.length() < 0.02:
		bone = c.node.global_basis.y
	var x := bone.normalized()
	var y := x.cross(Vector3.UP)
	if y.length() < 0.1:
		y = x.cross(Vector3.RIGHT)
	y = y.normalized()
	j.global_transform = Transform3D(Basis(x, y, x.cross(y)), at)
	j.node_a = j.get_path_to(p.body)
	j.node_b = j.get_path_to(c.body)
	j.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, SWING.get(c.base, 0.8))
	j.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, 0.3)
	return j


## The living hierarchy becomes a chain of rigid bodies.
func ragdoll() -> void:
	var root: Seg = by_name["pelvis"]
	var core: Array = [root]
	core.append_array(descendants(root))
	var old_root := root.node
	var is_seg_node := {}
	for s in core:
		is_seg_node[s.node] = true
	var made := {}
	for s in core:
		var rb := _new_body(s.node.global_transform)
		rb.mass = MASS[s.base]
		for ch in s.node.get_children():
			if not is_seg_node.has(ch):
				ch.reparent(rb)
		s.body = rb
		_add_shape(rb, s)
		made[s] = rb
	for s in core:
		s.node = made[s]
	for s in core:
		if s.parent != null:
			s.joint = _make_joint(s.parent, s)
	remove_child(old_root)
	old_root.queue_free()


## Explosion: throws pieces around and rips limbs off.
func blast_parts(pos: Vector3, radius: float) -> void:
	for s in segs.duplicate():
		if s.gone:
			continue
		var c: Vector3 = (s.ga + s.gb) * 0.5
		var d := c.distance_to(pos)
		if d > radius:
			continue
		var f := 1.0 - d / radius
		var dir := (c - pos).normalized()
		if s.body != null:
			s.body.sleeping = false
			s.body.apply_central_impulse((dir * 3.5 + Vector3(0, 1.8, 0)) * f * minf(s.body.mass, 8.0))
		if randf() < 0.6:
			_wound(s, s.mi.to_local(c - dir * s.r), 0.1)
		if G.gore_level >= 2 and s.base != "head" and f > 0.35:
			_rip(s, s.mi.to_local(c - dir * s.r * 0.85), 0.04 + 0.05 * f)
		if s.base == "head":
			if f > 0.62:
				burst_head(s, dir)
		elif s.base == "abdomen":
			if f > 0.68 and randf() < 0.55 and s.parent != null:
				if cut_through(s, 0.085, dir * 9.0) != null:
					G.gore.guts(c, dir)
		elif s.base != "pelvis" and s.base != "chest" and s.parent != null and randf() < f * f * 1.7:
			sever(s, (dir + Vector3(0, 0.6, 0)) * f * 8.0)


func destroy() -> void:
	for s in segs:
		if s.joint != null and is_instance_valid(s.joint):
			s.joint.queue_free()
	for rb in bodies:
		if is_instance_valid(rb):
			rb.queue_free()
	bodies.clear()
	queue_free()


# ------------------------------------------------------------------ hooks for the living (see npc.gd)

func _hurt(_s: Seg, _dir: Vector3, _dmg: float, _type: String, _force: float) -> void:
	pass


func _after_hit(s: Seg, point: Vector3, dir: Vector3, force: float) -> void:
	if not s.gone and s.body != null and is_instance_valid(s.body):
		s.body.sleeping = false
		s.body.apply_impulse(dir * force * 0.6, point - s.body.global_position)


func _lost(_group: Array) -> void:
	pass


func tear_distance(s: Seg) -> float:
	return {"head": 0.4, "l_upper": 0.36, "r_upper": 0.36, "l_fore": 0.3, "r_fore": 0.3, "l_thigh": 0.52, "r_thigh": 0.52,
		"l_shin": 0.42, "r_shin": 0.42}.get(s.base, 99.0)


func held_pull(_s: Seg, _pull: Vector3) -> void:
	pass


func on_grabbed(_s: Seg) -> void:
	pass


func on_released(_s: Seg, _vel: Vector3) -> void:
	pass
