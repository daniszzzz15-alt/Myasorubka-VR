class_name Player
extends Node3D
## The VR rig: head, controllers, arms, walking with the RIGHT stick only, health.
## Nothing at all is bound to the left stick.

const SPEED := 2.7

var origin: XROrigin3D
var cam: XRCamera3D
var grip_ctrl: Array[XRController3D] = []
var aim_ctrl: Array[XRController3D] = []
var arms: Array[Arm] = []
var xr_active := false
var health := 100.0
var dead := false
var dead_t := 0.0
var stick := Vector2.ZERO
var vy := 0.0
var torso_yaw := 0.0
var turn_ready := true
var hurt := 0.0
var since_hurt := 10.0
var head_fwd := Vector3.FORWARD
var fake: Array[Transform3D] = [Transform3D.IDENTITY, Transform3D.IDENTITY]   # hands when there is no headset

var _vig: MeshInstance3D
var _vig_mat: ShaderMaterial
var _death: Label3D
var _wrist: Label3D
var _hint: Label3D
var _hint_t := 16.0
var _down := [{}, {}]

const VIGNETTE := """
shader_type spatial;
render_mode unshaded, depth_test_disabled, cull_disabled, fog_disabled, shadows_disabled;
uniform float hurt = 0.0;
uniform float dead = 0.0;

void fragment() {
	float d = length(UV - vec2(0.5)) * 2.0;
	ALBEDO = mix(vec3(0.5, 0.0, 0.0), vec3(0.09, 0.0, 0.0), dead);
	ALPHA = max(smoothstep(0.22, 0.75, d) * hurt, dead * 0.86);
}
"""


func _ready() -> void:
	origin = XROrigin3D.new()
	add_child(origin)
	cam = XRCamera3D.new()
	cam.near = 0.05
	cam.far = 120.0
	origin.add_child(cam)
	for h in 2:
		var tracker := &"left_hand" if h == 0 else &"right_hand"
		var g := XRController3D.new()
		g.tracker = tracker
		g.pose = &"grip"
		origin.add_child(g)
		grip_ctrl.append(g)
		var a := XRController3D.new()
		a.tracker = tracker
		a.pose = &"aim"
		origin.add_child(a)
		aim_ctrl.append(a)
	for h in 2:
		var arm := Arm.new()
		add_child(arm)
		arm.setup(h)
		arms.append(arm)
		set_fake_hand(h, Vector3(-0.22 if h == 0 else 0.22, 1.22, -0.36), Basis.IDENTITY)

	_vig = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(1.2, 1.2)
	_vig.mesh = q
	var sh := Shader.new()
	sh.code = VIGNETTE
	_vig_mat = ShaderMaterial.new()
	_vig_mat.shader = sh
	_vig_mat.render_priority = 100
	_vig.material_override = _vig_mat
	_vig.position = Vector3(0, 0, -0.25)
	_vig.visible = false
	cam.add_child(_vig)

	_death = Mats.label("ТЫ ПОГИБ\n\nнажми A или курок", 64, Color(1.0, 0.35, 0.3))
	_death.no_depth_test = true
	_death.render_priority = 127
	_death.outline_render_priority = 126
	_death.position = Vector3(0, 0, -1.3)
	_death.visible = false
	cam.add_child(_death)

	_wrist = Mats.label("", 32)
	_wrist.pixel_size = 0.0007
	_wrist.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(_wrist)

	_hint = Mats.label("ПРАВЫЙ СТИК - идти и поворачиваться\nБоковая кнопка - взять   Курок - огонь\nA - прыжок      B - меню", 40)
	add_child(_hint)


## Desktop testing: place a hand relative to the play space; basis is the way the fingers point.
func set_fake_hand(h: int, pos: Vector3, hand: Basis) -> void:
	fake[h] = Transform3D(Basis(hand.x, hand.z, -hand.y), pos)


func grip_xf(h: int) -> Transform3D:
	if xr_active:
		return grip_ctrl[h].global_transform
	return origin.global_transform * fake[h]


func aim_basis(h: int) -> Basis:
	if xr_active:
		return aim_ctrl[h].global_basis.orthonormalized()
	var g := (origin.global_basis * fake[h].basis).orthonormalized()
	return Basis(g.x, -g.z, g.y)


func head_pos() -> Vector3:
	return cam.global_position


func chest_pos() -> Vector3:
	return cam.global_position + Vector3(0, -0.34, 0)


func feet_pos() -> Vector3:
	return Vector3(cam.global_position.x, origin.global_position.y, cam.global_position.z)


func spawn() -> void:
	health = 100.0
	dead = false
	vy = 0.0
	hurt = 0.0
	_death.visible = false
	for a in arms:
		a.release()
		a.reattach()
	var yaw := G.world.player_yaw - cam.rotation.y
	origin.global_transform = Transform3D(Basis(Vector3.UP, yaw), Vector3.ZERO)
	var off := origin.global_basis * Vector3(cam.position.x, 0, cam.position.z)
	origin.global_position = G.world.player_spawn - off
	torso_yaw = G.world.player_yaw


func haptic(h: int, amp: float, duration: float) -> void:
	if xr_active:
		aim_ctrl[h].trigger_haptic_pulse("haptic", 0.0, amp, duration, 0.0)


# ------------------------------------------------------------------ input

func _poll() -> void:
	for h in 2:
		_axis(h, "grip", aim_ctrl[h].get_float("grip"))
		_axis(h, "trigger", aim_ctrl[h].get_float("trigger"))
	_edge(1, "a", aim_ctrl[1].is_button_pressed("ax_button"))
	_edge(1, "b", aim_ctrl[1].is_button_pressed("by_button"))
	stick = aim_ctrl[1].get_vector2("primary")


func _axis(h: int, id: String, value: float) -> void:
	var was: bool = _down[h].get(id, false)
	if not was and value > 0.6:
		button(h, id, true)
	elif was and value < 0.35:
		button(h, id, false)


func _edge(h: int, id: String, now: bool) -> void:
	if now != _down[h].get(id, false):
		button(h, id, now)


func button(h: int, id: String, down: bool) -> void:
	_down[h][id] = down
	match id:
		"grip":
			if down:
				if not dead:
					arms[h].press_grip()
			else:
				arms[h].release_grip()
		"trigger":
			if not down:
				arms[h].release_trigger()
			elif G.ui.open and h == 1:
				G.ui.click()
			elif dead:
				_try_respawn()
			else:
				arms[h].press_trigger()
		"a":
			if down:
				if dead:
					_try_respawn()
				elif vy == 0.0:
					vy = 3.6
		"b":
			if down:
				G.ui.toggle()


func _try_respawn() -> void:
	if dead_t > 1.2:
		spawn()


# ------------------------------------------------------------------ health

func damage(amount: float, from: Vector3, arm := -1) -> void:
	if dead:
		return
	since_hurt = 0.0
	hurt = minf(1.0, hurt + 0.35 + amount / 40.0)
	if arm >= 0 and arms[arm].attached:
		arms[arm].hurt(amount * 1.6, from)
		health -= amount * 0.4
	else:
		health -= amount
		G.gore.blood(chest_pos(), (chest_pos() - from).normalized(), 0.35)
	haptic(0, 0.9, 0.12)
	haptic(1, 0.9, 0.12)
	G.sfx.play("pain", head_pos() + Vector3(0, -0.15, 0), -6.0, 0.75)
	if health <= 0.0:
		die()


func die() -> void:
	if dead:
		return
	dead = true
	dead_t = 0.0
	health = 0.0
	for a in arms:
		a.release()
	_death.visible = true
	G.sfx.play("die", head_pos(), -2.0, 0.85)


## The weapon the enemies should worry about: kind is "gun" or "blade".
func holding(kind: String) -> Weapon:
	for a in arms:
		if a.held != null and a.held.data.type == kind:
			return a.held
	return null


func hand_speed() -> float:
	return maxf(arms[0].hand_vel.length(), arms[1].hand_vel.length())


# ------------------------------------------------------------------ per tick

func tick(dt: float) -> void:
	if xr_active:
		_poll()
	since_hurt += dt
	if dead:
		dead_t += dt
		return
	if since_hurt > 7.0 and health < 100.0:
		health = minf(100.0, health + 4.0 * dt)
	_walk(dt)
	for a in arms:
		a.tick(dt)
	for i in 2:
		var a := arms[i]
		var o := arms[1 - i]
		if not a.attached and a.stub != null and o.carried == a.stub and a.stub.global_position.distance_to(a.shoulder) < 0.3:
			a.reattach()


func _walk(dt: float) -> void:
	var s := stick
	var right := head_fwd.cross(Vector3.UP)
	var move := Vector3.ZERO
	if absf(s.y) > 0.2:
		move += head_fwd * s.y
	if G.stick_strafe:
		if absf(s.x) > 0.2:
			move += right * s.x
	elif absf(s.x) > 0.7 and absf(s.x) > absf(s.y):
		if turn_ready:
			turn_ready = false
			snap_turn(-signf(s.x) * PI / 4.0)
	if absf(s.x) < 0.35:
		turn_ready = true
	move = move.limit_length(1.0)
	var head := cam.global_position
	var feet := origin.global_position.y
	var target := G.world.resolve_circle(head + move * SPEED * dt, 0.2, feet + 0.4, head.y)
	for n in G.npcs:
		if n.dead:
			continue
		var d: Vector3 = target - n.global_position
		d.y = 0.0
		if d.length() < 0.42 and d.length() > 0.001:
			target += d.normalized() * (0.42 - d.length())
	origin.global_position += Vector3(target.x - head.x, 0, target.z - head.z)
	head = cam.global_position
	var ground := G.world.ground_height(head.x, head.z, feet + 0.45, 0.15)
	var p := origin.global_position
	if p.y > ground + 0.003 or vy > 0.0:
		vy -= 9.8 * dt
		p.y += vy * dt
		if p.y <= ground and vy <= 0.0:
			p.y = ground
			vy = 0.0
	else:
		p.y = move_toward(p.y, ground, 3.0 * dt)
		vy = 0.0
	origin.global_position = p
	if p.y < G.world.kill_y:
		die()


func snap_turn(angle: float) -> void:
	var pivot := cam.global_position
	var t := origin.global_transform
	var r := Basis(Vector3.UP, angle)
	t.origin = pivot + r * (t.origin - pivot)
	t.basis = r * t.basis
	origin.global_transform = t
	torso_yaw += angle


# ------------------------------------------------------------------ per rendered frame

func frame(dt: float) -> void:
	var f := -cam.global_basis.z
	var flat := Vector3(f.x, 0, f.z)
	if flat.length() < 0.35:
		var up := cam.global_basis.y * (-signf(f.y))
		flat = Vector3(up.x, 0, up.z)
	if flat.length() > 0.01:
		head_fwd = flat.normalized()
	# the chest follows the head with a little lag
	var head_yaw := atan2(-head_fwd.x, -head_fwd.z)
	var diff := wrapf(head_yaw - torso_yaw, -PI, PI)
	torso_yaw += diff * minf(1.0, dt * 4.0)
	diff = wrapf(head_yaw - torso_yaw, -PI, PI)
	if absf(diff) > 0.9:
		torso_yaw = head_yaw - signf(diff) * 0.9
	var torso := Basis(Vector3.UP, torso_yaw)
	var head := cam.global_position
	for i in 2:
		var sh := head + torso * Vector3(arms[i].side * 0.185, -0.23, 0.07)
		arms[i].pose(dt, sh, torso, grip_xf(i), aim_basis(i))

	hurt = maxf(0.0, hurt - dt * 1.3)
	var low := 0.0
	if health < 35.0 and not dead:
		low = 0.32 + 0.14 * sin(Time.get_ticks_msec() * 0.007)
	_vig_mat.set_shader_parameter("hurt", maxf(hurt, low))
	_vig_mat.set_shader_parameter("dead", 1.0 if dead else 0.0)
	_vig.visible = hurt > 0.01 or low > 0.0 or dead

	var w := arms[0] if arms[0].attached else arms[1]
	_wrist.visible = w.attached and not dead
	_wrist.global_position = w.elbow.lerp(w.wrist, 0.72) + Vector3(0, 0.065, 0)
	_wrist.text = "HP %d\nУбито: %d" % [int(ceil(health)), G.kills]

	if _hint_t > 0.0:
		_hint_t -= dt
		var at := head + head_fwd * 1.7
		at.y = head.y - 0.05
		if _hint_t > 15.9:
			_hint.global_position = at
		_hint.global_position = _hint.global_position.lerp(at, minf(1.0, dt * 2.0))
		_hint.global_basis = Basis.looking_at(head_fwd, Vector3.UP)
		_hint.visible = _hint_t > 0.0 and not G.ui.open
