class_name Arm
extends Node3D
## One of the player's arms. Two-bone inverse kinematics; the elbow swivels away from walls and
## people, and stays where it is when there is nowhere left to go.

const L1 := 0.29            # shoulder - elbow
const L2 := 0.265           # elbow - wrist
const LIMIT := 1.65         # how far the elbow can swivel from its natural place (radians)
const MAX_HP := 60.0

static var _hand_cache := {}

var index := 0
var side := -1.0
var attached := true
var hp := MAX_HP
var lost_t := 0.0

var held: Weapon = null
var support: Weapon = null        # second hand on the other hand's weapon
var grab: NpcBody = null          # a body part in this hand
var grab_seg: NpcBody.Seg = null
var grab_local := Vector3.ZERO
var stub: RigidBody3D = null      # this arm after it was torn off
var carried: RigidBody3D = null   # the other torn off arm, held in this hand
var carried_off := Transform3D.IDENTITY

var shoulder := Vector3.ZERO
var elbow := Vector3.ZERO
var wrist := Vector3.ZERO
var swivel := 0.0
var elbow_blocked := false
var hand_xf := Transform3D.IDENTITY
var hand_vel := Vector3.ZERO
var elbow_vel := Vector3.ZERO
var grip := false
var trigger := false

var _upper: MeshInstance3D
var _fore: MeshInstance3D
var _hand: MeshInstance3D
var _stump: MeshInstance3D
var _mat: ShaderMaterial
var _prev_hand := Vector3.ZERO
var _prev_elbow := Vector3.ZERO
var _curl := Vector3(0.1, 0.1, 0.1)
var _recoil := 0.0
var _hit_t := {}
var _fresh := true


func setup(i: int) -> void:
	index = i
	side = -1.0 if i == 0 else 1.0
	_mat = Mats.body(Color(0.86, 0.63, 0.49), Color(0.11, 0.13, 0.17), Color(0.2, 0.2, 0.2))
	_upper = _piece(arm_mesh("upper", side))
	_fore = _piece(arm_mesh("fore", side))
	_hand = _piece(hand_mesh(side, 0.1, 0.1, 0.1))
	_stump = MeshInstance3D.new()
	_stump.mesh = Models.stump(0.047, 0.047, true, i)
	_stump.material_override = Mats.solid()
	_stump.visible = false
	add_child(_stump)


func _piece(mesh: ArrayMesh) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat
	add_child(mi)
	return mi


## Upper arm or forearm of the anatomy model (made for the right side, mirrored for the left).
static func arm_mesh(key: String, s: float) -> ArrayMesh:
	if s > 0.0:
		return Models.mesh(key)
	var k := key + "_left"
	if not Models.cache.has(k):
		Models.cache[k] = Models.build(Models.mirror(Models.arrays(key)))
	return Models.cache[k]


## The anatomy hand with its fingers bent by the given curl (cached).
static func hand_mesh(s: float, thumb: float, first: float, others: float) -> ArrayMesh:
	var t := roundi(thumb * 4.0)
	var a := roundi(first * 4.0)
	var b := roundi(others * 4.0)
	var key := "%d_%d_%d_%d" % [int(s), t, a, b]
	if not _hand_cache.has(key):
		var arr := _curled(t / 4.0, a / 4.0, b / 4.0)
		if s < 0.0:
			arr = Models.mirror(arr)
		_hand_cache[key] = Models.build(arr)
	return _hand_cache[key]


## Bends every vertex around the joints of the finger it belongs to (right hand, palm faces -X).
static func _curled(thumb: float, first: float, others: float) -> Dictionary:
	var hand := Models.arrays("palm")
	var v: PackedVector3Array = hand["v"].duplicate()
	var n: PackedVector3Array = hand["n"].duplicate()
	var roots: Array[Vector3] = []
	var dirs: Array[Vector3] = []
	var lens: Array[float] = []
	for f in Models.extra.fingers:
		var from := Vector3(f[0][0], f[0][1], f[0][2])
		var to := Vector3(f[1][0], f[1][1], f[1][2])
		roots.append(from)
		dirs.append((to - from).normalized())
		lens.append(from.distance_to(to))
	var joints := [0.04, 0.46, 0.74]
	for k in v.size():
		var p := v[k]
		var best := -1
		var best_r := 0.0135
		var best_s := 0.0
		for f in 5:
			var along := (p - roots[f]).dot(dirs[f])
			if along < -0.004:
				continue
			var r := p.distance_to(roots[f] + dirs[f] * minf(along, lens[f]))
			if r < best_r:
				best = f
				best_r = r
				best_s = along
		if best < 0:
			continue
		var curl := thumb if best == 4 else (first if best == 0 else others)
		if curl <= 0.0:
			continue
		var bend := [0.35, 0.65, 0.6] if best == 4 else [1.25, 1.5, 1.1]
		var toward := Vector3(-0.75, -0.65, 0) if best == 4 else Vector3.LEFT
		var axis := dirs[best].cross(toward).normalized()
		var normal := n[k]
		# the tip first, so that the joints nearer the palm carry it along
		for j in [2, 1, 0]:
			var at: float = joints[j] * lens[best]
			var w := smoothstep(at - 0.008, at + 0.008, best_s)
			if w <= 0.0:
				continue
			var turn := Basis(axis, bend[j] * curl * w)
			var pivot: Vector3 = roots[best] + dirs[best] * at
			p = pivot + turn * (p - pivot)
			normal = turn * normal
		v[k] = p
		n[k] = normal
	return {"v": v, "n": n, "c": hand["c"], "i": hand["i"]}


static func _bone(a: Vector3, b: Vector3, up: Vector3, mesh_len: float) -> Transform3D:
	var dir := b - a
	var l := maxf(dir.length(), 0.001)
	var z := -dir / l
	var x := up.cross(z)
	if x.length_squared() < 0.0004:
		x = Vector3.RIGHT.cross(z)
	x = x.normalized()
	var y := z.cross(x)
	return Transform3D(Basis(x, y, z * (l / mesh_len)), a)


## Called every rendered frame with the tracked controller.
func pose(dt: float, shoulder_pos: Vector3, torso: Basis, grip_xf: Transform3D, aim: Basis) -> void:
	var gp := grip_xf.origin
	var gb := grip_xf.basis.orthonormalized()
	var hb := Basis(gb.x, -gb.z, gb.y)   # hand: -Z fingers, +Y thumb
	shoulder = shoulder_pos
	# speeds are measured inside the play space, so walking does not count as punching
	var rig: Node3D = G.player.origin
	var local := rig.to_local(gp)
	if dt > 0.0001 and not _fresh:
		hand_vel = hand_vel.lerp(rig.global_basis * ((local - _prev_hand) / dt), 0.5)
	_prev_hand = local
	hand_xf = Transform3D(hb, gp)
	wrist = gp + hb * Vector3(0.022 * side, 0.0, 0.066)
	_recoil = move_toward(_recoil, 0.0, dt * 7.0)
	if not attached:
		var out := torso * Vector3(side * 0.7, -0.7, 0.0)
		_stump.global_transform = Transform3D(Models.up_basis(out.normalized()), shoulder + out.normalized() * 0.03)
		return
	_solve(dt, torso)
	var le := rig.to_local(elbow)
	if dt > 0.0001 and not _fresh:
		elbow_vel = rig.global_basis * ((le - _prev_elbow) / dt)
	_prev_elbow = le
	_fresh = false
	_upper.global_transform = _bone(shoulder, elbow, torso * Vector3(side, 0.3, 0), 0.283)
	_fore.global_transform = _bone(elbow, wrist, hb.y, 0.2527)
	_hand.global_transform = Transform3D(hb, wrist)
	_fingers(dt)
	if held != null:
		_place_weapon(hb, aim, gp)
	if carried != null and is_instance_valid(carried):
		carried.global_transform = hand_xf * carried_off


func _solve(dt: float, torso: Basis) -> void:
	var d := shoulder.distance_to(wrist)
	var stretch := maxf(1.0, d / ((L1 + L2) * 0.995))   # the hand always matches the controller
	var l1 := L1 * stretch
	var l2 := L2 * stretch
	var n := (wrist - shoulder).normalized()
	d = clampf(d, absf(l1 - l2) + 0.03, l1 + l2 - 0.001)
	var pole := torso * Vector3(side * 0.62, -0.7, 0.36)
	var u := pole - n * pole.dot(n)
	if u.length_squared() < 0.002:
		u = torso * Vector3(side, 0.0, 0.4)
		u -= n * u.dot(n)
	u = u.normalized()
	var v := n.cross(u) * side
	var ca := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	var base := shoulder + n * (l1 * ca)
	var rad := l1 * sqrt(maxf(0.0, 1.0 - ca * ca))
	var boxes := G.world.nearby(shoulder, 0.75)
	var caps: Array = []
	for npc in G.npcs:
		if npc == grab or npc.far_from(shoulder, 1.6):
			continue
		for s in npc.segs:
			if not s.gone and Geometry3D.get_closest_point_to_segment(shoulder, s.ga, s.gb).distance_to(shoulder) < 0.7 + s.r:
				caps.append(s)
	var target := 0.0
	elbow_blocked = false
	if _blocked(base + u * rad, boxes, caps):
		var best := 1000.0
		var found := false
		for step in range(-9, 10):
			var a := step * (LIMIT / 9.0)
			var cost := absf(a) * 0.6 + absf(a - swivel) * 0.4
			if cost >= best:
				continue
			if not _blocked(base + (u * cos(a) + v * sin(a)) * rad, boxes, caps):
				best = cost
				target = a
				found = true
		if not found:
			target = swivel        # cannot turn any further: leave the elbow as it is
			elbow_blocked = true
	swivel = move_toward(swivel, target, dt * 8.0)
	elbow = base + (u * cos(swivel) + v * sin(swivel)) * rad


func _blocked(e: Vector3, boxes: Array[AABB], caps: Array) -> bool:
	var points := [e, e.lerp(shoulder, 0.34), e.lerp(wrist, 0.34)]
	var radii := [0.055, 0.05, 0.042]
	for i in 3:
		var p: Vector3 = points[i]
		var r: float = radii[i]
		for b in boxes:
			if World.sphere_box(p, r, b):
				return true
		for c in caps:
			var rr: float = r + c.r
			if Geometry3D.get_closest_point_to_segment(p, c.ga, c.gb).distance_squared_to(p) < rr * rr:
				return true
	return false


func _fingers(dt: float) -> void:
	var want := Vector3(0.15, 0.1, 0.15)   # thumb, index, the rest
	var g := 0.0
	var t := 0.0
	if G.player.xr_active:
		g = G.player.aim_ctrl[index].get_float("grip")
		t = G.player.aim_ctrl[index].get_float("trigger")
	else:
		g = 1.0 if grip else 0.0
		t = 1.0 if trigger else 0.0
	if held != null:
		if held.is_melee():
			want = Vector3(1, 1, 1)
		else:
			want = Vector3(0.75, 0.3 + 0.5 * t, 1.0)
	elif grab != null or support != null or carried != null:
		want = Vector3(0.75, 0.75, 0.75)
	else:
		want = Vector3(maxf(g, t) * 0.8 + 0.1, t, g)
	_curl = _curl.move_toward(want, dt * 9.0)
	_hand.mesh = hand_mesh(side, _curl.x, _curl.y, _curl.z)


func _place_weapon(hb: Basis, aim: Basis, gp: Vector3) -> void:
	var b := aim
	var p := gp + aim * Vector3(0, 0.035, -0.012)
	if held.is_melee():
		b = Basis(-hb.x, -hb.z, -hb.y)
		p = gp
	var other: Arm = G.player.arms[1 - index]
	if other.support == held and held.data.has("fore"):
		var fore: Vector3 = held.data.fore
		var want := other.hand_xf.origin - p
		var have := b * fore
		if want.length() > 0.07 and have.length() > 0.05 and absf(want.normalized().dot(have.normalized())) < 0.999:
			b = (Basis(Quaternion(have.normalized(), want.normalized())) * b).orthonormalized()
	if _recoil > 0.0:
		b = b * Basis(Vector3.RIGHT, _recoil * 0.11)
		p += b.z * _recoil * 0.014
	held.global_transform = Transform3D(b, p)


func recoil(kick: float) -> void:
	_recoil = minf(2.0, _recoil + kick * 0.45)
	buzz(minf(1.0, 0.35 + kick * 0.2), 0.035 + kick * 0.02)


func buzz(amp: float, duration: float) -> void:
	G.player.haptic(index, amp, duration)


# ------------------------------------------------------------------ physics tick

func tick(dt: float) -> void:
	if not attached:
		lost_t -= dt
		if lost_t <= 0.0:
			reattach()
		return
	if held == null and grab == null and hand_vel.length() > 1.6:
		_strike(wrist + hand_xf.basis * Vector3(0, 0, -0.075), 0.055, hand_vel, 9.0)
	if elbow_vel.length() > 1.7 and hand_vel.length() > 0.8:
		_strike(elbow, 0.06, elbow_vel, 12.0)
	if grab != null:
		_drag()


## Punches and elbow strikes.
func _strike(point: Vector3, r: float, vel: Vector3, base: float) -> void:
	var now := Time.get_ticks_msec() * 0.001
	for n in G.npcs:
		if n.far_from(point, 1.3):
			continue
		var s: NpcBody.Seg = n.nearest_seg(point, r)
		if s == null:
			continue
		var id: int = n.get_instance_id()
		if now - _hit_t.get(id, -9.0) < 0.35:
			continue
		_hit_t[id] = now
		var speed := vel.length()
		G.sfx.play("thud", point, 3.0, 1.1)
		n.hit(s, point, vel.normalized(), base * clampf(speed / 2.0, 0.7, 2.4), "blunt", minf(speed * 2.2, 12.0))
		buzz(0.8, 0.06)


func _drag() -> void:
	if not is_instance_valid(grab) or grab_seg == null or grab_seg.gone:
		grab = null
		grab_seg = null
		return
	var s := grab_seg
	var at: Vector3 = s.node.to_global(grab_local)
	var pull := hand_xf.origin - at
	if s.body != null and is_instance_valid(s.body):
		s.body.sleeping = false
		s.body.freeze = false
		s.body.linear_velocity = (pull * 16.0).limit_length(9.0)
		s.body.angular_velocity *= 0.85
		if grab.dead and s.parent != null and (pull.length() > 0.3 or (pull.length() > 0.12 and hand_vel.length() > 2.4)):
			grab.sever(s, hand_vel * 0.6)
			buzz(1.0, 0.15)
	else:
		if pull.length() > grab.tear_distance(s):
			grab.sever(s, hand_vel * 0.8 + Vector3(0, 1, 0))
			buzz(1.0, 0.2)
		else:
			grab.held_pull(s, pull)
			if pull.length() > grab.tear_distance(s) * 0.6:
				buzz(0.3, 0.02)


# ------------------------------------------------------------------ grabbing

func press_grip() -> void:
	grip = true
	if not attached:
		return
	if G.grip_toggle and (held != null or grab != null or carried != null or support != null):
		release()
		return
	var p := hand_xf.origin
	var other: Arm = G.player.arms[1 - index]
	if not other.attached and other.stub != null and is_instance_valid(other.stub):
		var mid: Vector3 = other.stub.get_meta("mid", Vector3.ZERO)
		if Geometry3D.get_closest_point_to_segment(p, other.stub.global_position, other.stub.global_transform * mid).distance_to(p) < 0.22:
			carried = other.stub
			carried.freeze = true
			carried_off = hand_xf.affine_inverse() * carried.global_transform
			return
	var o := other.held
	if o != null and o.data.has("fore") and p.distance_to(o.global_transform * o.data.fore) < 0.14:
		support = o
		buzz(0.3, 0.03)
		return
	var best: Weapon = null
	var best_d := 0.2
	for w in G.weapons:
		if w.arm == self:
			continue
		var tip: Vector3 = w.global_transform * Vector3(0, 0, w.data.mid * 2.0)
		var d := Geometry3D.get_closest_point_to_segment(p, w.global_position, tip).distance_to(p)
		if d < best_d:
			best_d = d
			best = w
	if best != null:
		take(best)
		return
	var near := 0.085
	for n in G.npcs:
		if n.far_from(p, 1.5):
			continue
		var s: NpcBody.Seg = n.nearest_seg(p, near)
		if s != null:
			grab = n
			grab_seg = s
			grab_local = s.node.to_local(p)
			n.on_grabbed(s)
			buzz(0.6, 0.05)
			return


func take(w: Weapon) -> void:
	if held != null:
		release()
	if w.arm != null:
		w.arm.held = null
	if w.npc != null:
		w.npc.disarmed()
	w.arm = self
	w.npc = null
	w.resting = false
	w.velocity = Vector3.ZERO
	w.trigger = trigger
	w.reset_sweep()
	if not w.slot.is_empty():
		w.slot.weapon = null
		w.slot.timer = 3.0
		w.slot = {}
	held = w
	G.sfx.play("click", hand_xf.origin, -6.0)
	buzz(0.5, 0.04)


func release_grip() -> void:
	grip = false
	if G.grip_toggle:
		return
	release()


func release() -> void:
	support = null
	var vel := (hand_vel * 1.25).limit_length(16.0)
	if held != null:
		var w := held
		held = null
		var other: Arm = G.player.arms[1 - index]
		if other.support == w:
			other.support = null
			other.take(w)
		else:
			var spin := Vector3.ZERO
			if vel.length() > 2.5 and w.is_melee():
				spin = hand_xf.basis.x * -7.0
			w.drop(vel, spin)
	if grab != null:
		if is_instance_valid(grab):
			grab.on_released(grab_seg, vel)
		grab = null
		grab_seg = null
	if carried != null:
		if is_instance_valid(carried):
			carried.freeze = false
			carried.linear_velocity = vel
		carried = null


func press_trigger() -> void:
	trigger = true
	if held != null:
		held.trigger = true
		if held.kind == "grenade" and not held.armed:
			held.armed = true
			G.sfx.play("click", hand_xf.origin, 2.0, 1.4)
			buzz(0.8, 0.08)


func release_trigger() -> void:
	trigger = false
	if held != null:
		held.trigger = false


# ------------------------------------------------------------------ losing the arm

func hurt(amount: float, from: Vector3) -> void:
	if not attached:
		return
	hp -= amount
	var mid := elbow.lerp(wrist, 0.5)
	G.gore.blood(mid, (mid - from).normalized(), 0.6)
	if hp <= 0.0:
		sever((mid - from).normalized())


func sever(dir: Vector3) -> void:
	if not attached:
		return
	release()
	attached = false
	trigger = false
	lost_t = 25.0
	var rb := RigidBody3D.new()
	rb.collision_layer = 2
	rb.collision_mask = 1
	rb.mass = 3.0
	rb.angular_damp = 2.0
	G.main.debris.add_child(rb)
	rb.global_position = shoulder
	for src in [_upper, _fore, _hand]:
		var m := MeshInstance3D.new()
		m.mesh = src.mesh
		m.material_override = _mat
		rb.add_child(m)
		m.global_transform = src.global_transform
		src.visible = false
	for pair in [[shoulder.lerp(elbow, 0.1), elbow], [elbow, wrist]]:
		var a: Vector3 = pair[0]
		var b: Vector3 = pair[1]
		var cs := CollisionShape3D.new()
		var sh := CapsuleShape3D.new()
		sh.radius = 0.042
		sh.height = a.distance_to(b) + 0.084
		cs.shape = sh
		rb.add_child(cs)
		cs.global_transform = Transform3D(Models.up_basis((b - a).normalized()), (a + b) * 0.5)
	rb.set_meta("mid", elbow - shoulder)
	var cap := MeshInstance3D.new()
	cap.mesh = _stump.mesh
	cap.material_override = Mats.solid()
	rb.add_child(cap)
	var back := (shoulder - elbow).normalized()
	cap.global_transform = Transform3D(Models.up_basis(back), shoulder + back * 0.02)
	rb.apply_central_impulse((dir + Vector3(0, 0.6, 0)).normalized() * 6.0)
	stub = rb
	_stump.visible = true
	G.gore.spurt(_stump, Vector3.ZERO, Vector3.UP, 6.0)
	G.gore.blood(shoulder, dir, 1.0)
	G.gore.blood(shoulder, -back, 1.0)
	G.sfx.play("crunch", shoulder, 2.0)
	G.sfx.play("splat2", shoulder, 2.0)
	G.sfx.play("scream", G.player.head_pos(), -6.0, 0.8)


func reattach() -> void:
	if attached:
		return
	attached = true
	hp = MAX_HP
	lost_t = 0.0
	var other: Arm = G.player.arms[1 - index]
	if other.carried == stub:
		other.carried = null
	if stub != null and is_instance_valid(stub):
		stub.queue_free()
	stub = null
	for m in [_upper, _fore, _hand]:
		m.visible = true
	_stump.visible = false
	for ch in _stump.get_children():
		ch.queue_free()
	G.sfx.play("pump", shoulder, 0.0, 0.8)
	buzz(1.0, 0.2)
