class_name Maps
extends RefCounted
## The six maps. Everything is built from boxes.

const NAMES := ["Арена", "Склад", "Крыша ночью", "Лаборатория", "Подземелье", "Зимний двор"]
const GUNS := ["pistol", "revolver", "shotgun", "rifle", "smg", "minigun", "rocket"]
const MELEE := ["katana", "axe", "knife", "chainsaw", "hammer", "bat", "grenade"]


static func define(w: World, id: int) -> void:
	match id:
		0: _arena(w)
		1: _warehouse(w)
		2: _roof(w)
		3: _lab(w)
		4: _dungeon(w)
		_: _winter(w)


static func _room(w: World, hx: float, hz: float, height: float, floor_col: Color, wall_col: Color, floor_style := "tile", wall_style := "brick") -> void:
	w.box(Vector3(0, -0.5, 0), Vector3(hx * 2 + 1, 1, hz * 2 + 1), floor_col, floor_style)
	w.box(Vector3(0, height / 2, -hz - 0.25), Vector3(hx * 2 + 1, height, 0.5), wall_col, wall_style)
	w.box(Vector3(0, height / 2, hz + 0.25), Vector3(hx * 2 + 1, height, 0.5), wall_col, wall_style)
	w.box(Vector3(-hx - 0.25, height / 2, 0), Vector3(0.5, height, hz * 2), wall_col, wall_style)
	w.box(Vector3(hx + 0.25, height / 2, 0), Vector3(0.5, height, hz * 2), wall_col, wall_style)


## A weapon table; side is its yaw, weapons lie along its local Z.
static func _rack(w: World, pos: Vector3, yaw: float, kinds: Array) -> void:
	var size := Vector3(1.9, 0.07, 0.85)
	var turned := absf(sin(yaw)) > 0.5
	if turned:
		size = Vector3(size.z, size.y, size.x)
	w.box(pos + Vector3(0, 0.8, 0), size, Color(0.36, 0.22, 0.12), "plank")
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			w.decor(pos + Vector3(sx * (size.x / 2 - 0.07), 0.385, sz * (size.z / 2 - 0.07)), Vector3(0.07, 0.77, 0.07), Color(0.16, 0.14, 0.13))
	w.racks.append({"pos": pos + Vector3(0, 0.835, 0), "yaw": yaw, "kinds": kinds})


static func _racks(w: World, center: Vector3) -> void:
	_rack(w, center + Vector3(-1.35, 0, 0), 0.0, GUNS)
	_rack(w, center + Vector3(1.35, 0, 0), 0.0, MELEE)


static func _crate(w: World, pos: Vector3, s := 0.9, col := Color(0.55, 0.38, 0.18)) -> void:
	w.box(pos + Vector3(0, s / 2, 0), Vector3(s, s, s), col, "plank")


static func _arena(w: World) -> void:
	w.environment(Color(0.18, 0.34, 0.66), Color(0.96, 0.66, 0.42), 0.0, Color(0.55, 0.5, 0.5), Color(1.0, 0.9, 0.75), 0.9, 0.86)
	_room(w, 11, 11, 3.2, Color(0.72, 0.58, 0.38), Color(0.62, 0.52, 0.42))
	for x in [-5.0, 5.0]:
		for z in [-4.0, 4.0]:
			w.box(Vector3(x, 1.6, z), Vector3(0.9, 3.2, 0.9), Color(0.55, 0.5, 0.46), "brick")
			w.decor(Vector3(x, 3.35, z), Vector3(1.2, 0.3, 1.2), Color(0.42, 0.37, 0.33))
	for k in range(-2, 3):
		w.decor(Vector3(k * 4.2, 2.3, -10.97), Vector3(1.0, 1.6, 0.04), Color(0.58, 0.05, 0.05))
		w.decor(Vector3(k * 4.2, 2.3, 10.97), Vector3(1.0, 1.6, 0.04), Color(0.58, 0.05, 0.05))
	for step in 3:
		for side in [-1.0, 1.0]:
			w.decor(Vector3(side * (12.3 + step * 1.3), 2.9 + step * 0.8, 0), Vector3(1.3, 0.8, 24), Color(0.45, 0.38, 0.32), "brick")
	_crate(w, Vector3(-8, 0, -2))
	_crate(w, Vector3(-8, 0, -0.95))
	_crate(w, Vector3(-8, 0.9, -1.5))
	_crate(w, Vector3(7.5, 0, 2.5))
	for p in [Vector3(-10, 2.9, -10), Vector3(10, 2.9, -10), Vector3(-10, 2.9, 10), Vector3(10, 2.9, 10)]:
		w.lamp(p, Color(0.55, 0.32, 0.12), 9.0)
	w.player_spawn = Vector3(0, 0, 6)
	_racks(w, Vector3(0, 0, 8.6))
	w.spawns.assign([Vector3(0, 0, -8), Vector3(-7, 0, -7), Vector3(7, 0, -7), Vector3(-8, 0, 3), Vector3(8, 0, -2), Vector3(0, 0, -3)])


static func _warehouse(w: World) -> void:
	w.environment(Color(0.05, 0.06, 0.08), Color(0.1, 0.11, 0.13), 0.0, Color(0.42, 0.42, 0.46), Color(0.85, 0.9, 1.0), 0.6, 0.42)
	_room(w, 10, 13, 5.0, Color(0.42, 0.42, 0.43), Color(0.34, 0.38, 0.42), "tile", "plank")
	for x in [-5.0, 5.0]:
		for z in [-7.0, 1.0]:
			for lvl in [0.75, 1.65, 2.55]:
				w.box(Vector3(x, lvl, z), Vector3(1.1, 0.08, 5.0), Color(0.75, 0.42, 0.08), "plain")
			for k in 3:
				w.box(Vector3(x, 1.4, z - 2.5 + k * 2.5), Vector3(0.1, 2.8, 0.1), Color(0.2, 0.22, 0.26), "plain")
			for k in 4:
				_crate(w, Vector3(x, 0, z - 1.8 + k * 1.2), 0.71, Color(0.5 + 0.06 * (k % 2), 0.36, 0.2))
				w.box(Vector3(x, 1.99, z - 1.7 + k * 1.15), Vector3(0.7, 0.6, 0.7), [Color(0.2, 0.34, 0.45), Color(0.5, 0.38, 0.22), Color(0.45, 0.2, 0.16), Color(0.3, 0.4, 0.22)][k], "plank")
	for x in [-1.8, 1.8]:
		w.decor(Vector3(x, 0.006, -2), Vector3(0.12, 0.01, 20), Color(0.85, 0.68, 0.1))
	for p in [Vector3(-8.5, 0, -11), Vector3(8.5, 0, -11), Vector3(8.5, 0, -9.8), Vector3(-8.5, 0, 6)]:
		w.box(p + Vector3(0, 0.55, 0), Vector3(0.75, 1.1, 0.75), Color(0.6, 0.12, 0.08), "plain")
		w.decor(p + Vector3(0, 0.8, 0), Vector3(0.78, 0.07, 0.78), Color(0.2, 0.2, 0.2))
	for z in [-8.0, 0.0, 8.0]:
		w.decor(Vector3(0, 4.85, z), Vector3(20, 0.3, 0.3), Color(0.18, 0.2, 0.22))
		for x in [-4.0, 4.0]:
			w.lamp(Vector3(x * 0.5 if z == 0.0 else x, 4.3, z), Color(0.85, 0.72, 0.45), 8.5)
	w.player_spawn = Vector3(0, 0, 8)
	_racks(w, Vector3(0, 0, 11))
	w.spawns.assign([Vector3(0, 0, -11), Vector3(-7.5, 0, -10), Vector3(7.5, 0, -5), Vector3(-7.5, 0, -2), Vector3(7.5, 0, 4), Vector3(0, 0, -6)])


static func _roof(w: World) -> void:
	w.environment(Color(0.01, 0.012, 0.045), Color(0.13, 0.09, 0.22), 1.0, Color(0.34, 0.36, 0.55), Color(0.6, 0.7, 1.0), 0.55, 0.45, 0.008)
	w.kill_y = -7.0
	w.box(Vector3(0, -0.5, 0), Vector3(17, 1, 19), Color(0.25, 0.25, 0.28), "tile")
	w.decor(Vector3(0, -16, 0), Vector3(16.6, 30, 18.6), Color(0.13, 0.12, 0.17), "brick")
	for seg in [[Vector3(-8.35, 0.25, -5), Vector3(0.3, 0.5, 8)], [Vector3(-8.35, 0.25, 6.5), Vector3(0.3, 0.5, 5)], [Vector3(8.35, 0.25, 0), Vector3(0.3, 0.5, 11)],
			[Vector3(-4, 0.25, -9.35), Vector3(9, 0.5, 0.3)], [Vector3(0, 0.25, 9.35), Vector3(17, 0.5, 0.3)]]:
		w.box(seg[0], seg[1], Color(0.36, 0.33, 0.36), "brick")
	for p in [Vector3(-5, 0, -5), Vector3(4.5, 0, -2), Vector3(-4, 0, 3.5)]:
		w.box(p + Vector3(0, 0.55, 0), Vector3(1.7, 1.1, 1.2), Color(0.5, 0.52, 0.55), "plain")
		w.decor(p + Vector3(0, 1.14, 0), Vector3(1.0, 0.08, 1.0), Color(0.15, 0.15, 0.16))
		for k in 4:
			w.decor(p + Vector3(-0.55 + k * 0.37, 0.55, 0.61), Vector3(0.2, 0.7, 0.02), Color(0.2, 0.2, 0.22))
	w.box(Vector3(5.5, 1.3, -7), Vector3(3.2, 2.6, 2.4), Color(0.3, 0.2, 0.2), "brick")
	w.decor(Vector3(5.5, 1.05, -5.78), Vector3(1.0, 2.1, 0.05), Color(0.1, 0.1, 0.12))
	w.decor(Vector3(-7, 3.2, -8), Vector3(0.12, 6.4, 0.12), Color(0.45, 0.47, 0.5))
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for k in 14:
		var ang := TAU * k / 14.0 + 0.2
		var dist := rng.randf_range(26.0, 40.0)
		var hh := rng.randf_range(20.0, 40.0)
		var wd := rng.randf_range(5.0, 9.0)
		var c := Vector3(cos(ang) * dist, hh / 2.0 - 28.0, sin(ang) * dist)
		w.decor(c, Vector3(wd, hh, wd), Color(0.09, 0.09, 0.15), "plain")
		var face := -Vector3(cos(ang), 0, sin(ang))
		var along := Vector3(-face.z, 0, face.x)
		for n in 16:
			var at := c + face * (wd * 0.71) + along * rng.randf_range(-wd * 0.3, wd * 0.3) + Vector3(0, rng.randf_range(-hh * 0.1, hh * 0.45), 0)
			w.decor(at, Vector3(0.5, 0.7, 0.5), Color(2.0, 1.6, 0.7) if n % 3 else Color(0.7, 1.4, 2.0))
	w.lamp(Vector3(-7, 6.5, -8), Color(0.9, 0.08, 0.05), 9.0)
	w.lamp(Vector3(5.5, 2.5, -5.6), Color(0.9, 0.7, 0.3), 7.0)
	w.lamp(Vector3(-8, 1.6, 4), Color(0.9, 0.1, 0.7), 8.0)
	w.lamp(Vector3(8, 1.6, 4), Color(0.05, 0.6, 0.9), 8.0)
	w.lamp(Vector3(0, 3.5, 2), Color(0.3, 0.3, 0.45), 11.0, false)
	w.player_spawn = Vector3(0, 0, 5)
	_racks(w, Vector3(0, 0, 8.1))
	w.spawns.assign([Vector3(0, 0, -7), Vector3(-6, 0, -1), Vector3(6, 0, 1), Vector3(-2, 0, -3), Vector3(2, 0, -6), Vector3(6, 0, 5)])


static func _lab(w: World) -> void:
	w.environment(Color(0.02, 0.04, 0.04), Color(0.05, 0.1, 0.09), 0.0, Color(0.55, 0.62, 0.62), Color(0.85, 1.0, 0.95), 0.65, 0.66)
	_room(w, 9, 10, 3.4, Color(0.72, 0.76, 0.76), Color(0.66, 0.72, 0.72), "tile", "tile")
	for side in [-1.0, 1.0]:
		w.decor(Vector3(side * 8.97, 1.2, 0), Vector3(0.04, 0.25, 20), Color(0.1, 0.55, 0.4))
		w.decor(Vector3(0, 1.2, side * 9.97), Vector3(18, 0.25, 0.04), Color(0.1, 0.55, 0.4))
	for p in [Vector3(-7.5, 0, -8), Vector3(-7.5, 0, -4), Vector3(7.5, 0, -8), Vector3(7.5, 0, -4)]:
		w.box(p + Vector3(0, 0.15, 0), Vector3(1.3, 0.3, 1.3), Color(0.2, 0.22, 0.25), "plain")
		w.box(p + Vector3(0, 1.3, 0), Vector3(0.95, 2.0, 0.95), Color(0.16, 0.5, 0.34), "plain")
		w.box(p + Vector3(0, 2.45, 0), Vector3(1.3, 0.3, 1.3), Color(0.2, 0.22, 0.25), "plain")
		w.lamp(p + Vector3(-signf(p.x) * 0.9, 1.5, 0), Color(0.05, 0.6, 0.3), 4.5, false)
	var organs := ["brain", "heart", "liver", "lung", "stomach", "kidney"]
	var k := 0
	for p in [Vector3(-3.5, 0, -4), Vector3(3.5, 0, -4), Vector3(-3.5, 0, 2)]:
		w.box(p + Vector3(0, 0.85, 0), Vector3(2.0, 0.1, 0.9), Color(0.55, 0.6, 0.64), "plain")
		w.box(p + Vector3(0, 0.4, 0), Vector3(1.7, 0.8, 0.65), Color(0.34, 0.38, 0.42), "plain")
		for j in 2:
			var mi := Mats.model(organs[k % organs.size()], Mats.wet())
			mi.position = p + Vector3(-0.45 + j * 0.9, 1.02, 0)
			mi.scale = Vector3.ONE * 1.2
			w.add_child(mi)
			w.decor(p + Vector3(-0.45 + j * 0.9, 0.91, 0), Vector3(0.34, 0.02, 0.34), Color(0.8, 0.85, 0.88))
			k += 1
	for p in [Vector3(0, 3.2, -6), Vector3(0, 3.2, 2), Vector3(0, 3.2, 8)]:
		w.decor(p + Vector3(0, 0.15, 0), Vector3(2.0, 0.06, 0.5), Color(1.6, 1.8, 1.8))
		w.lamp(p, Color(0.35, 0.45, 0.45), 7.5, false)
	w.player_spawn = Vector3(0, 0, 5.5)
	_racks(w, Vector3(0, 0, 8.2))
	w.spawns.assign([Vector3(0, 0, -8), Vector3(-5.5, 0, -6), Vector3(5.5, 0, -6), Vector3(5.5, 0, 0), Vector3(-6, 0, 4), Vector3(0, 0, -2)])


static func _dungeon(w: World) -> void:
	w.environment(Color(0.0, 0.0, 0.0), Color(0.04, 0.025, 0.02), 0.0, Color(0.36, 0.28, 0.25), Color(1.0, 0.7, 0.45), 0.5, 0.3, 0.02)
	_room(w, 9, 12, 3.8, Color(0.3, 0.27, 0.25), Color(0.34, 0.3, 0.28), "tile", "brick")
	for x in [-4.0, 4.0]:
		for z in [-7.0, -1.0, 5.0]:
			w.box(Vector3(x, 1.9, z), Vector3(1.0, 3.8, 1.0), Color(0.4, 0.36, 0.33), "brick")
			w.decor(Vector3(x, 0.12, z), Vector3(1.3, 0.24, 1.3), Color(0.25, 0.22, 0.2))
		for z in [-4.0, 2.0]:
			w.decor(Vector3(x, 3.6, z), Vector3(0.7, 0.4, 5.0), Color(0.32, 0.28, 0.26), "brick")
	for z in [-9.0, -3.0, 3.0]:
		for side in [-1.0, 1.0]:
			w.decor(Vector3(side * 8.85, 1.85, z), Vector3(0.1, 0.45, 0.1), Color(0.25, 0.15, 0.08))
			_flame(w, Vector3(side * 8.8, 2.18, z))
	for z in [-7.0, -1.0, 5.0]:
		w.lamp(Vector3(-6.5 if z != -1.0 else 6.5, 2.4, z), Color(1.0, 0.5, 0.16), 9.0, false)
	w.lamp(Vector3(0, 2.8, -9), Color(0.8, 0.12, 0.05), 7.0, false)
	w.lamp(Vector3(6.5, 2.4, -7), Color(1.0, 0.5, 0.16), 9.0, false)
	w.lamp(Vector3(-6.5, 2.4, 3), Color(1.0, 0.5, 0.16), 9.0, false)
	for k in 9:
		var chain_x := -7.0 + (k * 37 % 15)
		var chain_z := -10.0 + (k * 53 % 19)
		for j in 6:
			w.decor(Vector3(chain_x, 3.7 - j * 0.16, chain_z), Vector3(0.05 if j % 2 else 0.02, 0.12, 0.02 if j % 2 else 0.05), Color(0.22, 0.22, 0.24))
	w.box(Vector3(0, 0.45, -10), Vector3(2.4, 0.9, 1.1), Color(0.24, 0.2, 0.2), "brick")
	w.decor(Vector3(0, 0.91, -10), Vector3(2.2, 0.02, 0.9), Color(0.35, 0.02, 0.02))
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for k in 36:
		var bone := Mats.model("bone" if k % 4 else "skull")
		bone.position = Vector3(rng.randf_range(-8.6, -6.8) if k % 2 else rng.randf_range(6.8, 8.6), rng.randf_range(0.02, 0.1), rng.randf_range(-11.6, -9.0))
		bone.rotation = Vector3(rng.randf_range(-0.3, 0.3) + PI / 2.0, rng.randf_range(0.0, TAU), 0)
		w.add_child(bone)
	w.player_spawn = Vector3(0, 0, 7.5)
	_racks(w, Vector3(0, 0, 10.2))
	w.spawns.assign([Vector3(0, 0, -8), Vector3(-7, 0, -7), Vector3(7, 0, -7), Vector3(-7, 0, 1), Vector3(7, 0, 2), Vector3(0, 0, -3)])


static func _flame(w: World, pos: Vector3) -> void:
	var p := CPUParticles3D.new()
	p.position = pos
	p.amount = 10
	p.lifetime = 0.5
	var bm := BoxMesh.new()
	bm.size = Vector3(0.09, 0.11, 0.09)
	bm.material = Mats.flat(Color(1.0, 0.55, 0.1))
	p.mesh = bm
	p.direction = Vector3.UP
	p.spread = 14.0
	p.gravity = Vector3(0, 0.6, 0)
	p.initial_velocity_min = 0.25
	p.initial_velocity_max = 0.55
	p.scale_amount_min = 0.4
	p.scale_amount_max = 1.1
	var curve := Curve.new()
	curve.add_point(Vector2(0, 1))
	curve.add_point(Vector2(1, 0.1))
	p.scale_amount_curve = curve
	w.add_child(p)


static func _winter(w: World) -> void:
	w.environment(Color(0.36, 0.48, 0.66), Color(0.76, 0.82, 0.9), 0.0, Color(0.62, 0.68, 0.8), Color(1.0, 0.96, 0.9), 0.65, 0.8, 0.018)
	w.box(Vector3(0, -0.5, 0), Vector3(27, 1, 27), Color(0.86, 0.89, 0.94), "plain")
	for side in [-1.0, 1.0]:
		w.box(Vector3(side * 13, 0.75, 0), Vector3(0.2, 1.5, 26), Color(0.4, 0.27, 0.16), "plank")
		w.box(Vector3(0, 0.75, side * 13), Vector3(26, 1.5, 0.2), Color(0.4, 0.27, 0.16), "plank")
		w.decor(Vector3(side * 13, 1.53, 0), Vector3(0.28, 0.07, 26), Color(0.95, 0.97, 1.0))
		w.decor(Vector3(0, 1.53, side * 13), Vector3(26, 0.07, 0.28), Color(0.95, 0.97, 1.0))
	for p in [Vector3(-8, 0, -8), Vector3(9, 0, -6), Vector3(-9, 0, 3), Vector3(7, 0, 8), Vector3(-15, 0, -9), Vector3(15, 0, 2), Vector3(3, 0, -15), Vector3(-5, 0, -16)]:
		w.box(p + Vector3(0, 0.6, 0), Vector3(0.45, 1.2, 0.45), Color(0.3, 0.2, 0.13), "plank")
		for k in 4:
			var s := 2.6 - k * 0.55
			w.decor(p + Vector3(0, 1.4 + k * 0.6, 0), Vector3(s, 0.45, s), Color(0.11, 0.29, 0.19))
			w.decor(p + Vector3(0, 1.66 + k * 0.6, 0), Vector3(s * 0.8, 0.07, s * 0.8), Color(0.93, 0.95, 1.0))
	w.box(Vector3(6, 1.4, -10), Vector3(5, 2.8, 3.4), Color(0.45, 0.26, 0.15), "plank")
	w.decor(Vector3(6, 3.0, -10), Vector3(5.6, 0.4, 4.0), Color(0.9, 0.92, 0.97))
	w.decor(Vector3(6, 3.4, -10), Vector3(4.2, 0.4, 2.6), Color(0.92, 0.94, 0.99))
	w.decor(Vector3(5, 1.0, -8.27), Vector3(1.0, 2.0, 0.06), Color(0.2, 0.11, 0.07))
	w.decor(Vector3(7.3, 1.5, -8.27), Vector3(0.9, 0.8, 0.06), Color(1.9, 1.4, 0.5))
	var sm := Vector3(-3, 0, -6)
	w.box(sm + Vector3(0, 0.4, 0), Vector3(0.8, 0.8, 0.8), Color(0.93, 0.95, 1.0), "plain")
	w.decor(sm + Vector3(0, 1.05, 0), Vector3(0.58, 0.55, 0.58), Color(0.93, 0.95, 1.0))
	w.decor(sm + Vector3(0, 1.52, 0), Vector3(0.38, 0.38, 0.38), Color(0.93, 0.95, 1.0))
	w.decor(sm + Vector3(0, 1.52, 0.25), Vector3(0.07, 0.07, 0.2), Color(0.95, 0.45, 0.05))
	w.lamp(Vector3(7.3, 1.6, -7.9), Color(0.9, 0.5, 0.12), 6.0, false)
	var snow := CPUParticles3D.new()
	snow.position = Vector3(0, 6, 0)
	snow.amount = 380
	snow.lifetime = 7.0
	snow.preprocess = 7.0
	snow.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	snow.emission_box_extents = Vector3(13, 0.3, 13)
	var bm := BoxMesh.new()
	bm.size = Vector3(0.028, 0.028, 0.028)
	bm.material = Mats.flat(Color(1, 1, 1))
	snow.mesh = bm
	snow.direction = Vector3.DOWN
	snow.spread = 20.0
	snow.gravity = Vector3(0.05, -0.12, 0)
	snow.initial_velocity_min = 0.5
	snow.initial_velocity_max = 0.9
	w.add_child(snow)
	w.player_spawn = Vector3(0, 0, 7)
	_racks(w, Vector3(0, 0, 10))
	w.spawns.assign([Vector3(0, 0, -9), Vector3(-7, 0, -4), Vector3(8, 0, -2), Vector3(-10, 0, 8), Vector3(10, 0, 8), Vector3(0, 0, -3)])
