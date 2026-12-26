class_name Weapon
extends Node3D
## All fourteen weapons: guns, the grenade and melee. Grip at the origin, barrel / blade toward -Z.

const DATA := {
	"pistol": {"name": "Пистолет", "type": "gun", "dmg": 34.0, "rate": 0.2, "mag": 15, "spread": 0.01, "pellets": 1, "auto": false, "reload": 1.0, "muzzle": Vector3(0, 0.03, -0.17), "snd": "pistol", "kick": 1.0, "mid": -0.06},
	"revolver": {"name": "Револьвер", "type": "gun", "dmg": 68.0, "rate": 0.45, "mag": 6, "spread": 0.007, "pellets": 1, "auto": false, "reload": 1.6, "muzzle": Vector3(0, 0.038, -0.26), "snd": "revolver", "kick": 2.0, "mid": -0.1},
	"shotgun": {"name": "Дробовик", "type": "gun", "dmg": 17.0, "rate": 0.75, "mag": 8, "spread": 0.05, "pellets": 8, "auto": false, "reload": 1.8, "muzzle": Vector3(0, 0.045, -0.63), "snd": "shotgun", "kick": 3.0, "mid": -0.17, "fore": Vector3(0, 0.012, -0.36)},
	"rifle": {"name": "Автомат", "type": "gun", "dmg": 34.0, "rate": 0.105, "mag": 30, "spread": 0.014, "pellets": 1, "auto": true, "reload": 1.5, "muzzle": Vector3(0, 0.042, -0.58), "snd": "rifle", "kick": 0.8, "mid": -0.13, "fore": Vector3(0, 0.035, -0.29)},
	"smg": {"name": "ПП", "type": "gun", "dmg": 20.0, "rate": 0.066, "mag": 40, "spread": 0.028, "pellets": 1, "auto": true, "reload": 1.2, "muzzle": Vector3(0, 0.035, -0.24), "snd": "smg", "kick": 0.5, "mid": -0.04},
	"minigun": {"name": "Миниган", "type": "gun", "dmg": 24.0, "rate": 0.045, "mag": 200, "spread": 0.03, "pellets": 1, "auto": true, "reload": 2.5, "muzzle": Vector3(0, 0.02, -0.58), "snd": "smg", "kick": 0.3, "mid": -0.24, "fore": Vector3(0, 0.11, -0.1)},
	"rocket": {"name": "Ракетница", "type": "gun", "dmg": 0.0, "rate": 1.0, "mag": 1, "spread": 0.0, "pellets": 1, "auto": false, "reload": 1.8, "muzzle": Vector3(0, 0.075, -0.56), "snd": "rocket", "kick": 3.0, "mid": -0.1, "fore": Vector3(0, -0.02, -0.17)},
	"grenade": {"name": "Граната", "type": "grenade", "mid": 0.0, "a": Vector3(0, -0.05, 0), "b": Vector3(0, 0.07, 0)},
	"katana": {"name": "Катана", "type": "blade", "dmg": 58.0, "a": Vector3(0, 0, -0.15), "b": Vector3(0, 0.03, -0.9), "r": 0.02, "hit": "cut", "min": 1.3, "mid": -0.38, "fore": Vector3(0, 0, 0.11)},
	"axe": {"name": "Топор", "type": "blade", "dmg": 78.0, "a": Vector3(0, 0.18, -0.34), "b": Vector3(0, 0.2, -0.54), "r": 0.035, "hit": "cut", "min": 1.4, "mid": -0.2, "fore": Vector3(0, 0, -0.22)},
	"knife": {"name": "Нож", "type": "blade", "dmg": 32.0, "a": Vector3(0, 0, -0.06), "b": Vector3(0, 0.01, -0.27), "r": 0.014, "hit": "cut", "min": 1.0, "mid": -0.08},
	"chainsaw": {"name": "Бензопила", "type": "blade", "dmg": 240.0, "a": Vector3(0, 0, -0.2), "b": Vector3(0, 0, -0.72), "r": 0.055, "hit": "saw", "min": 2.2, "mid": -0.3, "fore": Vector3(0, 0.105, -0.11)},
	"hammer": {"name": "Кувалда", "type": "blade", "dmg": 85.0, "a": Vector3(0, -0.09, -0.6), "b": Vector3(0, 0.09, -0.6), "r": 0.06, "hit": "blunt", "min": 1.3, "mid": -0.27, "fore": Vector3(0, 0, -0.25)},
	"bat": {"name": "Бита", "type": "blade", "dmg": 46.0, "a": Vector3(0, 0, -0.3), "b": Vector3(0, 0, -0.68), "r": 0.04, "hit": "blunt", "min": 1.4, "mid": -0.29, "fore": Vector3(0, 0, 0.09)},
}


class Rocket:
	extends Node3D
	var vel := Vector3.ZERO
	var life := 4.0
	var by_player := true
	var smoke := 0.0

	func _physics_process(dt: float) -> void:
		life -= dt
		var step := vel * dt
		var hit: Dictionary = G.main.trace(global_position, vel.normalized(), step.length() + 0.08, by_player)
		if hit.kind != "" or life <= 0.0:
			var at: Vector3 = hit.point if hit.kind != "" else global_position
			G.main.explode(at - vel.normalized() * 0.08, 3.6, 180.0)
			queue_free()
			return
		global_position += step
		smoke += dt
		if smoke > 0.03:
			smoke = 0.0
			G.gore.spark(global_position, -vel.normalized())


var kind := ""
var data: Dictionary
var arm: Arm = null          # player's hand holding it
var npc: Npc = null          # enemy holding it
var slot: Dictionary = {}    # weapon table slot it lies in
var ammo := 0
var cooldown := 0.0
var reload_t := 0.0
var spin_t := 0.0
var trigger := false
var fired_on_press := false
var velocity := Vector3.ZERO
var spin := Vector3.ZERO
var resting := true
var armed := false           # grenade pin pulled
var fuse := -1.0
var age := 0.0
var _prev_a := Vector3.ZERO
var _prev_b := Vector3.ZERO
var _has_prev := false
var _hits := {}
var _flash: MeshInstance3D
var _flash_t := 0.0
var _label: Label3D
var _loop: AudioStreamPlayer3D
var _fx_t := 0.0
var _clang_t := 0.0


func setup(k: String) -> Weapon:
	kind = k
	data = DATA[k]
	add_child(Mats.model(k))
	ammo = data.get("mag", 0)
	if is_gun():
		_flash = MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(0.16, 0.16)
		_flash.mesh = q
		_flash.material_override = Mats.flat(Color(1.0, 0.8, 0.3))
		_flash.position = data.muzzle + Vector3(0, 0, -0.03)
		var q2 := MeshInstance3D.new()
		q2.mesh = q
		q2.material_override = _flash.material_override
		q2.rotation = Vector3(0, PI / 2.0, 0)
		q2.scale = Vector3(1.6, 0.4, 1)
		_flash.add_child(q2)
		_flash.visible = false
		add_child(_flash)
		_label = Mats.label("", 28)
		_label.position = Vector3(0, 0.12, 0.04)
		_label.pixel_size = 0.0008
		_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_label.visible = false
		add_child(_label)
	return self


func is_gun() -> bool:
	return data.type == "gun"


func is_melee() -> bool:
	return data.type == "blade"


func muzzle_pos() -> Vector3:
	var m: Vector3 = data.get("muzzle", Vector3(0, 0, -0.2))
	return global_transform * m


## World end points of the dangerous part.
func edge() -> Array:
	var a: Vector3 = data.get("a", Vector3(0, 0, -0.05))
	var b: Vector3 = data.get("b", data.get("muzzle", Vector3(0, 0, -0.2)))
	return [global_transform * a, global_transform * b]


func reset_sweep() -> void:
	_has_prev = false


func fire(from: Vector3, dir: Vector3, by_player: bool) -> void:
	cooldown = data.rate
	ammo -= 1
	if kind == "rocket":
		var r := Rocket.new()
		r.add_child(Mats.box(Vector3(0.06, 0.06, 0.24), Mats.flat(Color(0.75, 0.15, 0.1))))
		G.main.debris.add_child(r)
		r.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT), from)
		r.vel = dir * 17.0
		r.by_player = by_player
	else:
		var pellets: int = data.pellets
		for k in pellets:
			var s: float = data.spread
			var d := (dir + Vector3(randfn(0.0, s), randfn(0.0, s), randfn(0.0, s))).normalized()
			var hit: Dictionary = G.main.trace(from, d, 45.0, by_player)
			match hit.kind:
				"npc":
					var target: NpcBody = hit.npc
					target.hit(hit.seg, hit.point, d, data.dmg, "pellet" if pellets > 1 else "bullet", 1.0 if pellets > 1 else 2.5)
				"world":
					G.gore.spark(hit.point, hit.normal)
				"player":
					G.player.damage(11.0, from, hit.arm)
			if k < 3:
				G.gore.tracer(from + d * 0.1, hit.point)
	if _flash != null:
		_flash.visible = true
		_flash.rotation.z = randf() * TAU
		_flash_t = 0.045
	G.sfx.play(data.snd, from, 2.0 if by_player else -2.0)
	if by_player:
		for n in G.npcs:
			n.shot_heard = 1.0
	if ammo <= 0:
		reload_t = data.reload


func _process(dt: float) -> void:
	if _flash != null and _flash.visible:
		_flash_t -= dt
		if _flash_t <= 0.0:
			_flash.visible = false


func tick(dt: float) -> void:
	age += dt
	cooldown = maxf(0.0, cooldown - dt)
	_clang_t = maxf(0.0, _clang_t - dt)
	if reload_t > 0.0:
		reload_t -= dt
		if reload_t <= 0.0:
			ammo = data.mag
			G.sfx.play("pump", global_position, -4.0)
	if _label != null:
		_label.visible = arm != null
		if arm != null:
			_label.text = "..." if reload_t > 0.0 else str(ammo)
	if fuse >= 0.0:
		fuse -= dt
		if fuse <= 0.0:
			var at := global_position
			G.main.remove_weapon(self)
			G.main.explode(at + Vector3(0, 0.15, 0), 3.6, 170.0)
			return
	if arm != null:
		_tick_held(dt)
	elif npc == null:
		_tick_loose(dt)
	_tick_saw_sound()


func _tick_held(dt: float) -> void:
	if is_gun():
		var want := trigger and reload_t <= 0.0
		if kind == "minigun":
			spin_t = clampf(spin_t + (dt if trigger else -dt * 2.0), 0.0, 0.55)
			want = want and spin_t >= 0.45
		if want and cooldown <= 0.0 and ammo > 0 and (data.auto or not fired_on_press):
			fired_on_press = true
			fire(muzzle_pos(), -global_basis.z, true)
			arm.recoil(data.kick)
		if not trigger:
			fired_on_press = false
	elif is_melee():
		sweep(dt)


func _tick_saw_sound() -> void:
	if kind != "chainsaw":
		return
	var on := arm != null or npc != null
	if on and _loop == null:
		_loop = G.sfx.looped("saw")
		add_child(_loop)
		_loop.play()
	if _loop != null:
		if not on:
			_loop.queue_free()
			_loop = null
		else:
			_loop.pitch_scale = 1.5 if trigger else 0.75
			_loop.volume_db = -3.0 if trigger else -13.0


## Melee hits: the blade is tested against every body part, including the path since the last tick.
func sweep(dt: float) -> void:
	var e := edge()
	var a: Vector3 = e[0]
	var b: Vector3 = e[1]
	if not _has_prev:
		_has_prev = true
		_prev_a = a
		_prev_b = b
		return
	var va := (a - _prev_a) / dt
	var vb := (b - _prev_b) / dt
	var v := vb if vb.length_squared() > va.length_squared() else va
	var speed := v.length()
	var sawing := kind == "chainsaw" and trigger
	var radius: float = data.get("r", 0.04)
	var min_speed: float = data.get("min", 2.0)
	var stab := v.dot(-global_basis.z) > 1.1 and (kind == "knife" or kind == "katana")
	if speed > min_speed or sawing or stab:
		var mid_a := (a + _prev_a) * 0.5
		var mid_b := (b + _prev_b) * 0.5
		var now := Time.get_ticks_msec() * 0.001
		var landed := false
		for n in G.npcs:
			if n.far_from(b, 2.6):
				continue
			for s in n.segs.duplicate():
				if s.gone:
					continue
				var reach: float = radius + s.r
				var point := Vector3.INF
				for pair in [[a, b], [mid_a, mid_b], [_prev_b, b]]:
					var cp := Geometry3D.get_closest_points_between_segments(pair[0], pair[1], s.ga, s.gb)
					if cp[0].distance_squared_to(cp[1]) < reach * reach:
						point = cp[0]
						break
				if point == Vector3.INF:
					continue
				var id: int = s.get_instance_id()
				var dir := v.normalized() if speed > 0.3 else -global_basis.z
				if sawing:
					_fx_t -= dt
					var fx := _fx_t <= 0.0
					if fx:
						_fx_t = 0.07
						G.sfx.play("splat", point, -8.0, 1.3)
						G.gore.scatter(point, 1, 1.6)
					n.hit(s, point, (dir + Vector3(0, 0.3, 0)).normalized(), data.dmg * dt, "saw", 0.15, fx)
					landed = true
				elif now - _hits.get(id, -10.0) > 0.4:
					_hits[id] = now
					var type: String = "stab" if stab and speed < 2.2 else data.hit
					var power: float = data.dmg * clampf(speed / 3.0, 0.5, 1.9)
					if type == "blunt":
						G.sfx.play("thud", point, 4.0)
						if power > 50.0:
							G.sfx.play("crunch", point, -2.0)
					else:
						G.sfx.play("slash", point, 1.0)
					n.hit(s, point, dir, power, type, clampf(speed * (2.2 if type == "blunt" else 0.8), 1.0, 14.0))
					landed = true
		if landed and arm != null:
			arm.buzz(0.9 if sawing else 0.7, 0.06)
		if not landed and speed > 2.6 and _clang_t <= 0.0 and G.world.sphere_hits(b, 0.015) and not G.world.sphere_hits(_prev_b, 0.015):
			_clang_t = 0.3
			G.sfx.play("clang" if kind != "bat" else "thud", b, -3.0)
			G.gore.spark(b, -v.normalized())
			if arm != null:
				arm.buzz(0.6, 0.05)
		if speed > 4.5 and _clang_t <= 0.0:
			_clang_t = 0.35
			G.sfx.play("whoosh", b, -8.0)
	_prev_a = a
	_prev_b = b


func drop(vel: Vector3, angular := Vector3.ZERO) -> void:
	arm = null
	npc = null
	trigger = false
	velocity = vel
	spin = angular
	resting = false
	age = 0.0
	if _label != null:
		_label.visible = false
	if armed and fuse < 0.0:
		fuse = 2.6
		G.sfx.play("click", global_position, 0.0, 0.7)


func _tick_loose(dt: float) -> void:
	if resting:
		return
	velocity.y -= 9.8 * dt
	var from := global_position
	var step := velocity * dt
	var hit := G.world.raycast(from, step.normalized(), step.length() + 0.04) if step.length() > 0.0001 else {}
	if not hit.is_empty():
		var n: Vector3 = hit.normal
		if velocity.length() > 2.0:
			G.sfx.play("clang" if is_melee() else "thud", from, -12.0)
		velocity = velocity.bounce(n) * 0.28
		spin *= 0.4
		global_position = hit.point + n * 0.045
		if n.y > 0.5 and velocity.length() < 1.0:
			_settle(hit.point.y)
	else:
		global_position = from + step
	if not resting and spin.length() > 0.1:
		rotate(spin.normalized(), spin.length() * dt)
	if is_melee() and velocity.length() > 4.0:
		sweep(dt)
	if global_position.y < G.world.kill_y:
		G.main.remove_weapon(self)


func _settle(floor_y: float) -> void:
	resting = true
	velocity = Vector3.ZERO
	var f := -global_basis.z
	var yaw := atan2(-f.x, -f.z)
	if kind == "grenade":
		global_basis = Basis(Vector3.UP, yaw)
		global_position.y = floor_y + 0.052
	else:
		global_basis = Basis(Vector3.UP, yaw) * Basis(Vector3.FORWARD, PI / 2.0)
		global_position.y = floor_y + 0.035
