class_name Gore
extends Node3D
## Blood, splats, flying pieces, sparks and explosions. Everything is pooled.

const MAX_SPLATS := 120
const MAX_CHUNKS := 60
const BLOOD := Color(0.42, 0.012, 0.01)

var bursts: Array[CPUParticles3D] = []
var mists: Array[CPUParticles3D] = []
var sparks: Array[CPUParticles3D] = []
var splats: Array[MeshInstance3D] = []
var splat_mats: Array[StandardMaterial3D] = []
var chunks: Array = []
var spurts: Array = []
var fading: Array = []
var _bi := 0
var _mi := 0
var _si := 0
var _pi := 0


func _ready() -> void:
	for k in 4:
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		m.alpha_scissor_threshold = 0.5
		m.albedo_texture = _splat_texture(k)
		m.albedo_color = BLOOD.darkened(0.06 * k)
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		splat_mats.append(m)
	for i in 14:
		bursts.append(_emitter(20, 0.6, 0.022, BLOOD.lightened(0.04), 26.0, Vector3(0, -9.8, 0)))
	for i in 6:
		mists.append(_emitter(9, 0.35, 0.05, Color(0.45, 0.02, 0.02, 0.38), 60.0, Vector3(0, -2.0, 0)))
	for i in 6:
		sparks.append(_emitter(9, 0.3, 0.012, Color(1.0, 0.8, 0.3), 55.0, Vector3(0, -7.0, 0)))


func _emitter(amount: int, lifetime: float, size: float, color: Color, spread: float, gravity: Vector3) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = lifetime
	p.one_shot = true
	p.emitting = false
	p.explosiveness = 0.92
	p.local_coords = false
	var bm := BoxMesh.new()
	bm.size = Vector3(size, size, size)
	bm.material = Mats.flat(color)
	p.mesh = bm
	p.spread = spread
	p.gravity = gravity
	p.scale_amount_min = 0.35
	p.scale_amount_max = 1.25
	add_child(p)
	return p


func _splat_texture(seed_value: int) -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = 100 + seed_value
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 0))
	var dots := [[32.0, 32.0, 13.0]]
	for i in 9:
		var a := rng.randf_range(0.0, TAU)
		dots.append([32.0 + cos(a) * 11.0, 32.0 + sin(a) * 11.0, rng.randf_range(3.0, 7.5)])
	for i in 8:
		var a := rng.randf_range(0.0, TAU)
		var far := rng.randf_range(19.0, 29.0)
		dots.append([32.0 + cos(a) * far, 32.0 + sin(a) * far, rng.randf_range(1.0, 2.8)])
		for j in 4:
			var d := lerpf(12.0, far, j / 4.0)
			dots.append([32.0 + cos(a) * d, 32.0 + sin(a) * d, 1.2])
	for d in dots:
		var cx: float = d[0]
		var cy: float = d[1]
		var r: float = d[2]
		for y in range(maxi(0, int(cy - r)), mini(64, int(cy + r) + 1)):
			for x in range(maxi(0, int(cx - r)), mini(64, int(cx + r) + 1)):
				if (x - cx) * (x - cx) + (y - cy) * (y - cy) <= r * r:
					img.set_pixel(x, y, Color(1, 1, 1, 1))
	return ImageTexture.create_from_image(img)


func clear() -> void:
	for s in splats:
		s.queue_free()
	splats = []
	_pi = 0
	for c in chunks:
		c.node.queue_free()
	chunks = []
	for s in spurts:
		if is_instance_valid(s.node):
			s.node.queue_free()
	spurts = []
	for f in fading:
		f.node.queue_free()
	fading = []


func _fire(p: CPUParticles3D, pos: Vector3, dir: Vector3, v_min: float, v_max: float) -> void:
	p.global_position = pos
	p.direction = dir
	p.initial_velocity_min = v_min
	p.initial_velocity_max = v_max
	p.restart()
	p.emitting = true


func blood(pos: Vector3, dir: Vector3, strength := 1.0) -> void:
	var out := (dir + Vector3(0, 0.3, 0)).normalized()
	_fire(bursts[_bi], pos, out, 0.6, 1.6 + 1.6 * strength)
	_bi = (_bi + 1) % bursts.size()
	if G.gore_level > 0 and strength > 0.4:
		_fire(mists[_mi], pos, out, 0.2, 1.2)
		_mi = (_mi + 1) % mists.size()
	if randf() < 0.5 * strength:
		var far := G.world.raycast(pos, (dir + Vector3(randf_range(-0.2, 0.2), randf_range(-0.3, 0.1), randf_range(-0.2, 0.2))).normalized(), 2.2)
		if not far.is_empty():
			splat(far.point, far.normal, randf_range(0.14, 0.34) * (0.5 + strength * 0.5))
	if randf() < 0.55:
		drip(pos + dir * randf_range(0.0, 0.5), randf_range(0.08, 0.2))


func spark(pos: Vector3, normal: Vector3) -> void:
	_fire(sparks[_si], pos + normal * 0.02, normal, 0.8, 2.6)
	_si = (_si + 1) % sparks.size()


## Splat on the floor under a point.
func drip(pos: Vector3, size: float) -> void:
	var y := G.world.ground_height(pos.x, pos.z, pos.y + 0.05, 0.0)
	if y > -100.0:
		splat(Vector3(pos.x, y, pos.z), Vector3.UP, size)


func splat(pos: Vector3, normal: Vector3, size: float, grow := false) -> void:
	var mi: MeshInstance3D
	var limit: int = [50, 90, MAX_SPLATS][G.gore_level]
	if splats.size() < limit:
		mi = MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2.ONE
		mi.mesh = q
		add_child(mi)
		splats.append(mi)
	else:
		_pi = (_pi + 1) % splats.size()
		mi = splats[_pi]
	mi.material_override = splat_mats[randi() % splat_mats.size()]
	var t := Vector3.UP if absf(normal.y) < 0.9 else Vector3.RIGHT
	var x := t.cross(normal).normalized()
	var y := normal.cross(x)
	var spin := Basis(normal, randf() * TAU)
	var b := spin * Basis(x, y, normal)
	var full := b.scaled_local(Vector3(size, size, 1.0))
	mi.global_transform = Transform3D(full, pos + normal * randf_range(0.006, 0.012))
	if grow:
		mi.global_transform = Transform3D(b.scaled_local(Vector3(0.1, 0.1, 1.0)), mi.global_position)
		var tw := mi.create_tween()
		tw.tween_property(mi, "global_transform", Transform3D(full, mi.global_position), 5.0)


## A pulsing jet of blood from a stump.
func spurt(parent: Node3D, local_pos: Vector3, local_dir: Vector3, life: float) -> void:
	if spurts.size() > 10:
		var old: Dictionary = spurts.pop_front()
		if is_instance_valid(old.node):
			old.node.queue_free()
	var p := CPUParticles3D.new()
	p.amount = G.amount(36)
	p.lifetime = 0.55
	p.local_coords = false
	var bm := BoxMesh.new()
	bm.size = Vector3(0.018, 0.018, 0.018)
	bm.material = Mats.flat(BLOOD.lightened(0.05))
	p.mesh = bm
	p.direction = local_dir
	p.spread = 10.0
	p.gravity = Vector3(0, -9.8, 0)
	p.initial_velocity_min = 0.8
	p.initial_velocity_max = 2.4
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.3
	p.position = local_pos
	parent.add_child(p)
	spurts.append({"node": p, "t": 0.0, "life": life, "drip": 0.0})


func chunk(key: String, pos: Vector3, vel: Vector3, size := 1.0) -> void:
	if chunks.size() >= MAX_CHUNKS:
		var old: Dictionary = chunks.pop_front()
		old.node.queue_free()
	var mi := Mats.model(key, Mats.wet())
	add_child(mi)
	mi.global_position = pos
	mi.scale = Vector3.ONE * size
	chunks.append({"node": mi, "vel": vel, "spin": Vector3(randf_range(-9, 9), randf_range(-9, 9), randf_range(-9, 9)), "rest": false, "hits": 0})


func scatter(pos: Vector3, count: int, speed: float) -> void:
	for i in G.amount(count):
		var key: String = ["chunk_a", "chunk_b", "chunk_b", "chunk_fat"].pick_random()
		chunk(key, pos, Vector3(randf_range(-1, 1), randf_range(0.1, 1.3), randf_range(-1, 1)) * speed, randf_range(0.5, 1.15))


func head_burst(pos: Vector3, dir: Vector3) -> void:
	for key in ["skull_a", "skull_b", "skull_c", "skull_d", "jaw"].slice(0, G.amount(5)):
		chunk(key, pos, dir * 1.4 + Vector3(randf_range(-2, 2), randf_range(0.5, 3), randf_range(-2, 2)))
	for i in 2:
		chunk("eye", pos, dir * 1.5 + Vector3(randf_range(-1, 1), randf_range(1, 2.5), randf_range(-1, 1)))
	chunk("brain", pos, dir * 1.2 + Vector3(randf_range(-1, 1), 1.5, randf_range(-1, 1)), 0.75)
	scatter(pos, 10, 2.6)
	for i in 4:
		blood(pos, Vector3(randf_range(-1, 1), randf_range(0, 1), randf_range(-1, 1)).normalized(), 1.0)
	G.sfx.play("crunch", pos, 4.0)
	G.sfx.play("splat2", pos, 2.0)


func guts(pos: Vector3, dir: Vector3) -> void:
	chunk("guts", pos, dir + Vector3(0, 0.6, 0))
	chunk("liver", pos, dir * 0.8 + Vector3(randf_range(-1, 1), 1.0, randf_range(-1, 1)))
	chunk("stomach", pos, dir * 0.8 + Vector3(randf_range(-1, 1), 1.2, randf_range(-1, 1)))
	if G.gore_level > 1:
		chunk("kidney", pos, Vector3(randf_range(-1.5, 1.5), 1.5, randf_range(-1.5, 1.5)))
	scatter(pos, 6, 1.6)
	G.sfx.play("splat2", pos, 3.0)


func tracer(a: Vector3, b: Vector3) -> void:
	var l := a.distance_to(b)
	if l < 0.3:
		return
	var mi := Mats.box(Vector3(0.006, 0.006, minf(l, 12.0)), Mats.flat(Color(1.0, 0.86, 0.45)))
	add_child(mi)
	var dir := (b - a) / l
	mi.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT), a + dir * minf(l, 12.0) * 0.5)
	fading.append({"node": mi, "t": 0.05, "grow": 0.0})


func explosion(pos: Vector3) -> void:
	for k in 2:
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.35 - k * 0.12
		sm.height = sm.radius * 2.0
		sm.radial_segments = 12
		sm.rings = 6
		mi.mesh = sm
		mi.material_override = Mats.flat(Color(1.0, 0.45, 0.05, 0.75) if k == 0 else Color(1.0, 0.92, 0.55))
		add_child(mi)
		mi.global_position = pos
		fading.append({"node": mi, "t": 0.22 - k * 0.07, "grow": 22.0})
	for i in 14:
		var d := Vector3(randf_range(-1, 1), randf_range(-0.2, 1), randf_range(-1, 1)).normalized()
		var mi := Mats.box(Vector3.ONE * randf_range(0.05, 0.16), Mats.flat([Color(1.0, 0.55, 0.05), Color(0.16, 0.14, 0.13), Color(0.32, 0.3, 0.28)].pick_random()))
		add_child(mi)
		mi.global_position = pos + d * 0.2
		fading.append({"node": mi, "t": randf_range(0.25, 0.6), "grow": 0.0, "vel": d * randf_range(2.0, 6.0)})
	for i in 4:
		spark(pos, Vector3(randf_range(-1, 1), 1, randf_range(-1, 1)).normalized())


func tick(dt: float) -> void:
	for i in range(chunks.size()):
		var c: Dictionary = chunks[i]
		if c.rest:
			continue
		var n: Node3D = c.node
		var v: Vector3 = c.vel
		v.y -= 9.8 * dt
		var p := n.global_position + v * dt
		if G.world.sphere_hits(p, 0.025):
			var floor_y := G.world.ground_height(p.x, p.z, n.global_position.y + 0.02, 0.02)
			if floor_y > -100.0 and p.y < floor_y + 0.03:
				c.hits += 1
				if c.hits < 3:
					G.gore.splat(Vector3(p.x, floor_y, p.z), Vector3.UP, randf_range(0.06, 0.15))
				if v.y < -2.0:
					G.sfx.play("splat", p, -14.0, 1.4)
				p.y = floor_y + 0.03
				v = Vector3(v.x * 0.5, -v.y * 0.25, v.z * 0.5)
				c.spin *= 0.5
				if v.length() < 0.5:
					c.rest = true
			else:
				v = Vector3(-v.x * 0.3, v.y * 0.5, -v.z * 0.3)
				p = n.global_position
				if c.hits == 0:
					G.gore.splat(p, v.normalized() if v.length() > 0.1 else Vector3.UP, 0.1)
				c.hits += 1
		n.global_position = p
		var spin: Vector3 = c.spin
		if spin.length() > 0.1:
			n.rotate(spin.normalized(), spin.length() * dt)
		c.vel = v
		if p.y < G.world.kill_y:
			c.rest = true
			n.visible = false
	for i in range(spurts.size() - 1, -1, -1):
		var s: Dictionary = spurts[i]
		if not is_instance_valid(s.node):
			spurts.remove_at(i)
			continue
		var p: CPUParticles3D = s.node
		s.t += dt
		s.drip += dt
		var fade := clampf(1.0 - s.t / s.life, 0.0, 1.0)
		var beat := maxf(0.0, sin(s.t * 8.5))
		p.initial_velocity_min = 0.2 + 1.1 * beat * fade
		p.initial_velocity_max = 0.5 + 2.6 * beat * fade
		if s.drip > 0.45 and fade > 0.0:
			s.drip = 0.0
			drip(p.global_position, randf_range(0.1, 0.25))
		if s.t > s.life:
			p.emitting = false
		if s.t > s.life + 1.0:
			p.queue_free()
			spurts.remove_at(i)
	for i in range(fading.size() - 1, -1, -1):
		var f: Dictionary = fading[i]
		f.t -= dt
		var n: Node3D = f.node
		if f.grow > 0.0:
			n.scale += Vector3.ONE * f.grow * dt
		if f.has("vel"):
			n.global_position += f.vel * dt
			f.vel *= 1.0 - 3.0 * dt
		if f.t <= 0.0:
			n.queue_free()
			fading.remove_at(i)
