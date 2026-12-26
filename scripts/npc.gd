class_name Npc
extends NpcBody
## A living enemy. Its decisions come from the neural network trained in brain/train.py;
## this script only turns them into walking, animation and attacks.

const KINDS := {
	"grunt": {"name": "Обычный", "hp": 100.0, "weapons": [""], "brains": ["brave", "coward", "sly"], "bulk": 1.0, "shirt": Color(0.2, 0.36, 0.55)},
	"knifer": {"name": "Ножевик", "hp": 90.0, "weapons": ["knife", "knife", "axe"], "brains": ["brave", "sly"], "bulk": 0.95, "shirt": Color(0.13, 0.13, 0.15)},
	"gunner": {"name": "Стрелок", "hp": 80.0, "weapons": ["pistol", "pistol", "smg"], "brains": ["sly", "coward", "brave"], "bulk": 1.0, "shirt": Color(0.3, 0.36, 0.18)},
	"brute": {"name": "Громила", "hp": 210.0, "weapons": ["bat", "hammer"], "brains": ["brave"], "bulk": 1.24, "shirt": Color(0.52, 0.12, 0.09)},
}
const SKINS := [Color(0.93, 0.72, 0.58), Color(0.82, 0.6, 0.44), Color(0.64, 0.45, 0.31), Color(0.45, 0.3, 0.21), Color(0.96, 0.79, 0.67)]
const SHIRTS := [Color(0.2, 0.36, 0.55), Color(0.72, 0.62, 0.2), Color(0.55, 0.55, 0.6), Color(0.45, 0.2, 0.45), Color(0.15, 0.45, 0.45), Color(0.8, 0.8, 0.78)]
const PANTS := [Color(0.14, 0.17, 0.27), Color(0.2, 0.18, 0.15), Color(0.1, 0.1, 0.11), Color(0.3, 0.29, 0.22)]
const LINES := {
	"attack": ["Получай!", "Иди сюда!", "Сейчас я тебя!", "На!", "Ну всё!"],
	"shoot": ["Стой!", "Огонь!", "Не уйдёшь!", "Ложись!"],
	"surrender": ["Сдаюсь!", "Не стреляй!", "Хватит! Пожалуйста!", "Всё, всё, я понял!", "Не убивай!"],
	"panic": ["А-А-А!", "Бежим!", "Нет-нет-нет!", "Спасите!", "Он псих!"],
	"aimed": ["Эй, убери это!", "Не целься в меня!", "Спокойно...", "Только попробуй!"],
	"arm": ["МОЯ РУКА!!", "Рука! Где моя рука?!", "А-А-А, РУКА!"],
	"leg": ["МОЯ НОГА!!", "Я не могу встать!", "Нога!!"],
	"ally": ["Ты что наделал?!", "Он его убил!", "Ах ты гад!", "Серёга!!"],
	"taunt": ["И это всё?", "Промазал!", "Ну давай!", "Боишься?", "Подходи!"],
	"pain": ["Ай!", "Ох...", "Больно!", "Ты чего?!", "Ах ты!"],
	"grab": ["Отпусти!", "Пусти меня!", "Не трогай!", "Эй-эй-эй!"],
	"dead": ["Игрок готов!", "Так тебе!", "Лежи!"],
}
const CORE_PARTS := ["head", "chest"]

var kind := "grunt"
var brain_name := "brave"
var health := 100.0
var max_health := 100.0
var arm_lost := [false, false]
var leg_lost := false
var weapon: Weapon = null
var out := PackedFloat32Array()
var pain := 0.0
var fear := 0.0
var anger := 0.0
var ally := 0.0
var mood := 0.0
var mem1 := 0.0
var mem2 := 0.0
var aim := 0.0
var dmg_acc := 0.0
var shot_heard := 0.0
var ally_event := false
var think_t := 0.0
var cooldown := 1.0
var vel := Vector3.ZERO
var knock := Vector3.ZERO
var fall_v := 0.0
var yaw := 0.0
var phase := 0.0
var clock := 0.0
var attack_t := -1.0
var attack_dur := 0.0
var strike_at := 0.0
var attack_kind := ""
var attack_arm := 1
var struck := false
var pose := {}
var kick := Vector3.ZERO
var head_kick := Vector3.ZERO
var held_t := 0.0
var say_t := 0.0
var say_cd := 0.0
var stuck_t := 0.0
var detour_t := 0.0
var detour := 1.0
var voice := 1.0
var dead_t := 0.0
var surrendering := false
var panicking := false
var ducking := false
var _label: Label3D


func setup(k: String, at: Vector3) -> void:
	kind = k
	var info: Dictionary = KINDS[k]
	bulk = info.bulk
	max_health = info.hp
	health = max_health
	brain_name = info.brains.pick_random()
	out.resize(9)
	var shirt: Color = SHIRTS.pick_random() if k == "grunt" else info.shirt
	var skin: Color = SKINS.pick_random()
	if k == "brute":
		shirt = skin          # bare chest: the model as it is
	build_body(skin, shirt, PANTS.pick_random())
	global_position = at
	yaw = atan2(-(G.player.head_pos().x - at.x), -(G.player.head_pos().z - at.z))
	rotation.y = yaw
	for id in ORDER:
		pose[id] = Vector3.ZERO
	voice = randf_range(0.85, 1.2) * (0.72 if k == "brute" else 1.0)
	think_t = randf() * 0.1
	clock = randf() * 10.0
	_label = Mats.label("", 40)
	_label.pixel_size = 0.0022
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.visible = false
	add_child(_label)
	var id: String = info.weapons.pick_random()
	if id != "":
		weapon = G.main.spawn_weapon(id, Transform3D(Basis(), at + Vector3(0, 1.0, 0)))
		weapon.npc = self
		weapon.resting = false
	update_capsules()
	if weapon != null:
		_carry_weapon()


func say(key: String, force := false) -> void:
	if dead or (say_cd > 0.0 and not force):
		return
	_label.text = LINES[key].pick_random()
	say_t = 1.7
	say_cd = randf_range(2.0, 4.0)


func shout(text: String) -> void:
	if dead:
		return
	_label.text = text
	say_t = 2.0
	say_cd = 2.5


func _cry(id: String, volume := 0.0) -> void:
	G.sfx.play(id, bounds_c + Vector3(0, 0.5, 0), volume, voice)


func tick(dt: float) -> void:
	update_capsules()
	if dead:
		dead_t += dt
		return
	clock += dt
	think_t -= dt
	if think_t <= 0.0:
		think_t += 0.1
		_think()
	_move(dt)
	if dead:
		return
	_animate(dt)
	_fight(dt)
	_carry_weapon()
	say_t -= dt
	say_cd -= dt
	_label.visible = say_t > 0.0
	if not by_name.head.gone:
		_label.global_position = by_name.head.node.global_position + Vector3(0, 0.45, 0)


# ------------------------------------------------------------------ the brain

func _think() -> void:
	var pl := G.player
	var to := pl.head_pos() - global_position
	to.y = 0.0
	var d := to.length()
	var gun := pl.holding("gun")
	var blade := pl.holding("blade")
	var want := 0.0
	for a in pl.arms:
		if a.held != null and a.held.is_gun():
			var m := a.held.muzzle_pos()
			var target := bounds_c + Vector3(0, 0.2, 0)
			if (-a.held.global_basis.z).angle_to(target - m) < 0.16:
				want = 1.0
	if want > 0.0 and aim < 0.3 and randf() < 0.5:
		say("aimed")
	aim = clampf(aim + (want - aim) * 0.22, 0.0, 1.0)
	var swinging := d < 2.6 and pl.hand_speed() > 2.2
	var dmg := dmg_acc / max_health
	dmg_acc = 0.0
	var ev := ally_event
	ally_event = false
	if ev:
		say("ally")
	ally = 1.0 if ev else ally * 0.97
	pain = clampf(pain * 0.86 + dmg * 2.5, 0.0, 1.0)
	var was_hit := 1.0 if dmg > 0.0 else 0.0
	var seen := 1.0 if ev else 0.0
	fear = clampf(fear * 0.975 + was_hit * 0.35 + shot_heard * 0.05 + seen * 0.45 + aim * 0.012, 0.0, 1.0)
	anger = clampf(anger * 0.985 + was_hit * 0.3 + seen * 0.3, 0.0, 1.0)
	shot_heard = 0.0
	mood = 0.9 * mood + 0.1 * randfn(0.0, 2.0)
	var obs := PackedFloat32Array([
		minf(d, 12.0) / 12.0, exp(-d / 1.5), aim, 1.0 if gun != null else 0.0, 1.0 if blade != null else 0.0, 1.0 if swinging else 0.0,
		clampf(health / max_health, 0.0, 1.0), (0.5 if arm_lost[0] else 0.0) + (0.5 if arm_lost[1] else 0.0), 1.0 if leg_lost else 0.0,
		pain, fear, anger, ally,
		1.0 if weapon != null and weapon.is_gun() else 0.0, 1.0 if weapon != null and weapon.is_melee() else 0.0,
		clampf(cooldown, 0.0, 1.0), clampf(pl.health / 100.0, 0.0, 1.0), clampf(mood, -1.0, 1.0), mem1, mem2])
	out = G.brain.act(self, brain_name, obs)
	mem1 = out[7]
	mem2 = out[8]

	var peace := G.peaceful or pl.dead
	var give_up := out[4] > 0.4 and not peace
	var run := out[5] > 0.4 and not give_up and not peace
	ducking = out[3] > 0.3 and not give_up and not peace and d < 4.0
	if give_up and not surrendering:
		say("surrender", true)
		disarm_drop()
	if run and not panicking:
		say("panic", true)
		_cry("scream2", -4.0)
	surrendering = give_up
	panicking = run
	if out[6] > 0.5 and not give_up and not run and not peace and randf() < 0.04:
		say("taunt")
	if pl.dead and d < 5.0 and randf() < 0.02:
		say("dead")


# ------------------------------------------------------------------ walking

func attack_range() -> float:
	if weapon == null:
		return 1.0 * (1.0 + (bulk - 1.0) * 0.5)
	if weapon.is_gun():
		return 11.0
	return 1.25 if weapon.kind == "knife" else 1.5


func _move(dt: float) -> void:
	var pl := G.player
	var to := pl.head_pos() - global_position
	to.y = 0.0
	var d := to.length()
	var fwd := to / maxf(d, 0.01)
	var right := fwd.cross(Vector3.UP)
	var v := Vector3.ZERO
	var speed := 2.1
	if G.peaceful or pl.dead:
		if int(clock / 4.0) % 2 == 0:
			v = Vector3(sin(int(clock / 8.0) * 2.4), 0, cos(int(clock / 8.0) * 2.4)) * 0.35
	elif panicking:
		v = (-fwd + right * sin(clock * 2.0) * 0.8).normalized()
		speed = 3.1
	elif not surrendering:
		var m := out[0] if absf(out[0]) > 0.25 else 0.0
		var stop := 0.85 if weapon == null or weapon.is_melee() else 3.5
		if m > 0.0 and d < stop:
			m = 0.0
		if d < 0.6:
			m = -0.5
		var side := out[1] * 0.7 if absf(out[1]) > 0.35 else 0.0
		if side != 0.0 and int(clock * 0.7) % 2 == 1:
			side = -side
		if d < 1.6 and weapon == null and not ducking:
			side *= 0.3
		v = fwd * m + right * side
		if m > 0.8 and d > 3.5:
			speed = 2.7
	if detour_t > 0.0 and v.length() > 0.1:
		detour_t -= dt
		v = v.rotated(Vector3.UP, detour * 1.5)
	v = v.limit_length(1.0)
	if ducking:
		speed *= 0.6
	if leg_lost:
		speed = 0.45
	if attack_t >= 0.0:
		v *= 0.3
	vel = vel.move_toward(v * speed, dt * 9.0)
	var before := global_position
	var next := before + (vel + knock) * dt
	knock = knock.move_toward(Vector3.ZERO, dt * 7.0)

	if held_t > 0.0:
		held_t -= dt
		next = before
	# do not walk off ledges on purpose
	var ahead := G.world.ground_height(next.x, next.z, before.y + 0.45, 0.05)
	if ahead < before.y - 0.7 and knock.length() < 1.6 and fall_v == 0.0:
		next = before
		vel *= -0.3
		detour = -detour
		detour_t = 0.6
	next = G.world.resolve_circle(next, 0.22 * bulk, before.y + 0.35, before.y + (0.8 if leg_lost else 1.7))
	for other in G.npcs:
		if other == self or other.dead:
			continue
		var push: Vector3 = next - other.global_position
		push.y = 0.0
		var l := push.length()
		if l < 0.5 and l > 0.001:
			next += push / l * (0.5 - l) * 0.5
	var from_pl := next - pl.feet_pos()
	from_pl.y = 0.0
	var pl_gap := from_pl.length()
	if pl_gap < 0.5 and pl_gap > 0.001:
		next += from_pl / pl_gap * (0.5 - pl_gap)
	var ground := G.world.ground_height(next.x, next.z, before.y + 0.45, 0.1)
	if next.y > ground + 0.02:
		fall_v += 9.8 * dt
		next.y -= fall_v * dt
		if next.y <= ground:
			next.y = ground
			fall_v = 0.0
	else:
		next.y = ground
		fall_v = 0.0
	global_position = next
	# stuck against something: try to go around
	if v.length() > 0.5 and Vector2(next.x - before.x, next.z - before.z).length() < speed * dt * 0.2:
		stuck_t += dt
		if stuck_t > 0.45:
			stuck_t = 0.0
			detour = 1.0 if randf() < 0.5 else -1.0
			detour_t = 0.8
	else:
		stuck_t = 0.0
	var face := fwd
	if panicking and vel.length() > 0.5:
		face = vel.normalized()
	yaw = lerp_angle(yaw, atan2(-face.x, -face.z), minf(1.0, dt * 7.0))
	rotation.y = yaw
	if global_position.y < G.world.kill_y:
		die(Vector3.ZERO, null)


# ------------------------------------------------------------------ animation

func _animate(dt: float) -> void:
	var rot := {}
	for id in ORDER:
		rot[id] = Vector3.ZERO
	var speed := Vector2(vel.x, vel.z).length()
	phase += dt * (2.5 + speed * 2.8)
	var stride := clampf(speed / 2.4, 0.0, 1.0)
	var breathe := sin(clock * 2.1) * 0.025
	rot.chest.x = breathe - 0.1 * pain
	rot.abdomen.x = -0.1 * stride - 0.14 * pain
	rot.l_upper = Vector3(0.05, 0, -0.11)
	rot.r_upper = Vector3(0.05, 0, 0.11)
	rot.l_fore.x = 0.2
	rot.r_fore.x = 0.2
	var amp := 0.62 * stride
	rot.l_thigh.x = sin(phase) * amp
	rot.r_thigh.x = -sin(phase) * amp
	rot.l_shin.x = -maxf(0.0, sin(phase + 1.9)) * 1.15 * stride - 0.05
	rot.r_shin.x = -maxf(0.0, sin(phase + PI + 1.9)) * 1.15 * stride - 0.05
	rot.l_upper.x += -sin(phase) * 0.45 * stride
	rot.r_upper.x += sin(phase) * 0.45 * stride
	var to := G.player.chest_pos() - (global_position + Vector3(0, 1.4, 0))
	var pitch := atan2(to.y, maxf(0.3, Vector2(to.x, to.z).length()))
	rot.head.x = clampf(pitch * 0.6, -0.4, 0.4)
	var armed_gun := weapon != null and weapon.is_gun()
	var near := Vector2(to.x, to.z).length() < 3.0

	if surrendering:
		var shake := sin(clock * 17.0) * 0.05
		rot.l_upper = Vector3(0.15, 0, -1.6 + shake)
		rot.l_fore = Vector3(0, 0, -1.5)
		rot.r_upper = Vector3(0.15, 0, 1.6 - shake)
		rot.r_fore = Vector3(0, 0, 1.5)
		rot.l_thigh.x += 0.25
		rot.r_thigh.x += 0.25
		rot.l_shin.x -= 0.5
		rot.r_shin.x -= 0.5
		rot.head.x = -0.25
	elif panicking:
		rot.l_upper = Vector3(2.3 + sin(clock * 11.0) * 0.5, 0, -0.45)
		rot.r_upper = Vector3(2.3 - sin(clock * 11.0) * 0.5, 0, 0.45)
		rot.l_fore.x = 0.9
		rot.r_fore.x = 0.9
		rot.abdomen.x = -0.25
		rot.head.y = sin(clock * 4.0) * 0.5
	elif not G.peaceful:
		if armed_gun:
			rot.r_upper = Vector3(PI / 2.0 + pitch - 0.05, 0, -0.02)
			rot.r_fore = Vector3(0.04, 0, 0)
			rot.l_upper = Vector3(PI / 2.0 + pitch - 0.3, 0, 0.55)
			rot.l_fore = Vector3(0.45, 0, 0)
		elif weapon != null:
			rot.r_upper = Vector3(0.55, 0, 0.2)
			rot.r_fore = Vector3(1.1, 0, 0)
		elif near:
			rot.l_upper = Vector3(0.55, 0, -0.14)
			rot.r_upper = Vector3(0.55, 0, 0.14)
			rot.l_fore = Vector3(1.9, 0, -0.1)
			rot.r_fore = Vector3(1.9, 0, 0.1)
	if ducking and not surrendering:
		rot.l_thigh.x += 0.8
		rot.r_thigh.x += 0.8
		rot.l_shin.x -= 1.5
		rot.r_shin.x -= 1.5
		rot.abdomen.x -= 0.4
		rot.head.x += 0.3
	# clutching a wounded belly
	if not by_name.abdomen.wounds.is_empty() and not armed_gun and not surrendering and attack_t < 0.0 and health < max_health * 0.55:
		rot.l_upper = Vector3(0.45, 0, 0.35)
		rot.l_fore = Vector3(1.6, 0, 0.3)
		rot.abdomen.x -= 0.25
	if attack_t >= 0.0:
		_attack_pose(rot, pitch)
	if held_t > 0.0:
		rot.l_upper = Vector3(1.4 + sin(clock * 13.0) * 0.6, 0, -0.3)
		rot.r_upper = Vector3(1.4 - sin(clock * 13.0) * 0.6, 0, 0.3)
		rot.head.y = sin(clock * 9.0) * 0.6
		rot.chest.y = sin(clock * 7.0) * 0.35

	kick = kick.lerp(Vector3.ZERO, minf(1.0, dt * 7.0))
	head_kick = head_kick.lerp(Vector3.ZERO, minf(1.0, dt * 9.0))
	rot.chest += kick
	rot.abdomen += kick * 0.6
	rot.head += head_kick

	if leg_lost:
		# crawling on the belly
		rot.pelvis = Vector3(-1.45, 0, sin(phase) * 0.15 * stride)
		rot.abdomen = Vector3(0.05, 0, 0)
		rot.chest = Vector3(0.15, 0, 0) + kick
		rot.head = Vector3(1.1, 0, 0) + head_kick
		var reach := sin(clock * 5.0) * 0.55 * clampf(stride * 4.0, 0.15, 1.0)
		rot.l_upper = Vector3(2.55 + reach, 0, -0.35)
		rot.r_upper = Vector3(2.55 - reach, 0, 0.35)
		rot.l_fore = Vector3(0.6 - reach, 0, 0)
		rot.r_fore = Vector3(0.6 + reach, 0, 0)
		rot.l_thigh = Vector3(0.1, 0, -0.1)
		rot.r_thigh = Vector3(0.1, 0, 0.1)
		rot.l_shin = Vector3(-0.25, 0, 0)
		rot.r_shin = Vector3(-0.25, 0, 0)

	var k := 1.0 - exp(-13.0 * dt)
	for id in ORDER:
		var p: Vector3 = pose[id]
		p = p.lerp(rot[id], k)
		pose[id] = p
		var s: Seg = by_name[id]
		if not s.gone and is_core(s):
			s.node.rotation = p
	var hip: Node3D = by_name.pelvis.node
	var h := 0.2
	if not leg_lost:
		var l: Vector3 = pose.l_thigh
		var r: Vector3 = pose.r_thigh
		var ls: Vector3 = pose.l_shin
		var rs: Vector3 = pose.r_shin
		h = 0.03 + maxf(0.405 * cos(l.x) + 0.5 * cos(l.x + ls.x), 0.405 * cos(r.x) + 0.5 * cos(r.x + rs.x))
	hip.position.y = lerpf(hip.position.y, h, minf(1.0, dt * 14.0))


func _attack_pose(rot: Dictionary, pitch: float) -> void:
	var p := attack_t / attack_dur
	var right := attack_arm == 1
	var up := "r_upper" if right else "l_upper"
	var fore := "r_fore" if right else "l_fore"
	var s := 1.0 if right else -1.0
	match attack_kind:
		"punch":
			if p < 0.42:
				rot[up] = Vector3(0.35, 0, 0.25 * s)
				rot[fore] = Vector3(2.2, 0, 0)
				rot.chest.y = -0.45 * s
			else:
				rot[up] = Vector3(1.6 + pitch, 0, -0.1 * s)
				rot[fore] = Vector3(0.1, 0, 0)
				rot.chest.y = 0.45 * s
				rot.abdomen.x -= 0.15
		"swing":
			if p < 0.6:
				var w := clampf(p / 0.35, 0.0, 1.0)
				rot[up] = Vector3(0.6 + 2.2 * w, 0, 0.3 * s)
				rot[fore] = Vector3(1.25, 0, 0)
				rot.chest.y = -0.4 * s
				rot.abdomen.x += 0.12
			else:
				rot[up] = Vector3(0.75 + pitch, 0, -0.25 * s)
				rot[fore] = Vector3(0.35, 0, 0)
				rot.chest.y = 0.45 * s
				rot.abdomen.x -= 0.3
		"shoot":
			if p > 0.65:
				rot[up].x += 0.3


# ------------------------------------------------------------------ attacking

func _fight(dt: float) -> void:
	cooldown = maxf(0.0, cooldown - dt)
	if attack_t >= 0.0:
		attack_t += dt
		if not struck and attack_t >= strike_at:
			struck = true
			_strike()
		if attack_t >= attack_dur:
			attack_t = -1.0
		return
	var pl := G.player
	if G.peaceful or pl.dead or surrendering or panicking or cooldown > 0.0 or held_t > 0.0 or leg_lost and weapon == null and pl.head_pos().y - global_position.y > 1.0:
		return
	if out[2] <= 0.15 or (arm_lost[0] and arm_lost[1]):
		return
	var to := pl.head_pos() - global_position
	var flat := Vector2(to.x, to.z).length()
	if flat > attack_range() or (-global_basis.z).angle_to(Vector3(to.x, 0, to.z)) > 0.7:
		return
	attack_arm = 1 if not arm_lost[1] else 0
	if weapon == null:
		attack_kind = "punch"
		if not arm_lost[0] and not arm_lost[1]:
			attack_arm = randi() % 2
		attack_dur = 0.62
		strike_at = 0.36
		cooldown = randf_range(1.0, 1.6)
	elif weapon.is_gun():
		var from := weapon.muzzle_pos()
		var target := pl.chest_pos()
		if not G.world.raycast(from, (target - from).normalized(), from.distance_to(target)).is_empty():
			return
		attack_kind = "shoot"
		attack_dur = 0.9
		strike_at = 0.6
		cooldown = randf_range(1.5, 2.6)
	else:
		attack_kind = "swing"
		attack_dur = 0.98
		strike_at = 0.66
		cooldown = randf_range(1.5, 2.2)
	attack_t = 0.0
	struck = false
	if randf() < 0.3:
		say("shoot" if attack_kind == "shoot" else "attack")
		_cry("grunt", -4.0)


func _strike() -> void:
	var pl := G.player
	if pl.dead:
		return
	if attack_kind == "shoot":
		if weapon == null:
			return
		var muzzle := weapon.muzzle_pos()
		var target := pl.chest_pos() if randf() < 0.8 else pl.head_pos()
		var dir := (target - muzzle).normalized()
		var s := 0.04
		dir = (dir + Vector3(randfn(0, s), randfn(0, s), randfn(0, s))).normalized()
		weapon.ammo = maxi(weapon.ammo, 1)
		weapon.fire(muzzle, dir, false)
		return
	var part: Seg = by_name["r_fore" if attack_arm == 1 else "l_fore"]
	var hand: Vector3 = part.node.global_transform * Vector3(0, -0.33, 0) if not part.gone else global_position + Vector3(0, 1.3, 0)
	var head := pl.head_pos()
	var flat := Vector2(head.x - global_position.x, head.z - global_position.z).length()
	if flat > attack_range() + 0.25:
		return
	G.sfx.play("whoosh", hand, -6.0)
	var target := head if randf() < 0.3 else pl.chest_pos()
	# a weapon held in the way parries the blow
	for a in pl.arms:
		if a.held != null and a.attached:
			var e := a.held.edge()
			var cp := Geometry3D.get_closest_points_between_segments(hand, target, e[0], e[1])
			if cp[0].distance_to(cp[1]) < 0.16:
				G.sfx.play("clang", cp[0], 0.0)
				G.gore.spark(cp[0], (hand - target).normalized())
				a.buzz(1.0, 0.1)
				kick.x += 0.35
				cooldown += 0.4
				if weapon == null and a.held.is_melee():
					var mine := nearest_seg(hand, 0.2)
					if mine != null:
						hit(mine, hand, (hand - target).normalized(), 24.0, "cut", 2.0)
				return
	var dmg := 7.0 * (2.0 if kind == "brute" else 1.0)
	var sharp := false
	if weapon != null:
		dmg = {"knife": 14.0, "axe": 22.0, "bat": 18.0, "hammer": 30.0}.get(weapon.kind, 12.0)
		sharp = weapon.kind == "knife" or weapon.kind == "axe"
	# arms raised in front are hit first
	var which := -1
	for a in pl.arms:
		if not a.attached:
			continue
		for pair in [[a.elbow, a.wrist], [a.shoulder.lerp(a.elbow, 0.5), a.elbow]]:
			var cp := Geometry3D.get_closest_points_between_segments(hand, target, pair[0], pair[1])
			if cp[0].distance_to(cp[1]) < 0.11:
				which = a.index
				break
		if which >= 0:
			break
	G.sfx.play("slash" if sharp else "thud", target, 2.0)
	pl.damage(dmg, global_position + Vector3(0, 1.2, 0), which)


func _carry_weapon() -> void:
	if weapon == null:
		return
	var fore: Seg = by_name.r_fore
	if arm_lost[1] or fore.gone or not is_core(fore):
		disarm_drop()
		return
	var xf := fore.node.global_transform
	var f := xf.basis.orthonormalized()
	var at := xf * Vector3(0, -0.32, 0)
	if weapon.is_gun():
		weapon.global_transform = Transform3D(Basis(f.x, -f.z, f.y), at + Basis(f.x, -f.z, f.y) * Vector3(0, 0.035, -0.012))
	else:
		var z := (f.z + f.y * 0.55).normalized()
		var y := (-f.y - z * (-f.y).dot(z)).normalized()
		weapon.global_transform = Transform3D(Basis(y.cross(z), y, z), at)


func disarm_drop(impulse := Vector3.ZERO) -> void:
	if weapon == null:
		return
	var w := weapon
	weapon = null
	if is_instance_valid(w) and w.npc == self:
		w.drop(Vector3(randf_range(-1, 1), 1.8, randf_range(-1, 1)) + impulse, Vector3(randf_range(-5, 5), randf_range(-5, 5), 0))


## The player pulled the weapon out of its hand.
func disarmed() -> void:
	weapon = null
	anger = minf(1.0, anger + 0.3)
	fear = minf(1.0, fear + 0.3)
	say("aimed", true)


# ------------------------------------------------------------------ getting hurt

func _hurt(s: Seg, dir: Vector3, dmg: float, type: String, force: float) -> void:
	if dead or not is_core(s):
		return
	var dealt: float = dmg * {"head": 2.4, "chest": 1.0, "abdomen": 0.9, "pelvis": 0.8}.get(s.base, 0.45)
	if type == "blunt" and s.base != "head":
		dealt *= 0.6
	health -= dealt
	dmg_acc += dealt
	var local := global_basis.orthonormalized().inverse() * dir
	var k := minf(force, 6.0) * 0.07
	if s.base == "head":
		head_kick += Vector3(local.z * k * 2.0, 0, -local.x * k)
	kick += Vector3(local.z * k, local.x * k * 0.8, -local.x * k * 0.5)
	knock += Vector3(dir.x, 0, dir.z) * minf(force, 12.0) * (0.16 if type == "blunt" else 0.06)
	if type != "saw" or randf() < 0.03:
		cooldown = maxf(cooldown, 0.35)
		if say_cd <= 0.0:
			say("pain")
			_cry("pain", -2.0)
	if type == "blunt" and force > 5.0:
		attack_t = -1.0


func _after_hit(s: Seg, point: Vector3, dir: Vector3, force: float) -> void:
	if not dead and health <= 0.0:
		die(dir * maxf(force, 2.0), s)
	else:
		super._after_hit(s, point, dir, force)


func _lost(group: Array) -> void:
	if dead:
		return
	var fatal := false
	for g in group:
		var side := 0 if g.base.begins_with("l_") else 1
		if g.base.ends_with("upper") or g.base.ends_with("fore"):
			if not arm_lost[side]:
				arm_lost[side] = true
				health -= 22.0
				pain = 1.0
				fear = 1.0
				shout(LINES.arm.pick_random())
				_cry("scream", 3.0)
				attack_t = -1.0
				if side == 1:
					disarm_drop()
		elif g.base.ends_with("thigh") or g.base.ends_with("shin"):
			if not leg_lost:
				leg_lost = true
				health -= 25.0
				pain = 1.0
				fear = 1.0
				shout(LINES.leg.pick_random())
				_cry("scream", 3.0)
		elif g.base in CORE_PARTS:
			fatal = true
	if fatal or health <= 0.0:
		die(Vector3.ZERO, null)


func blast(pos: Vector3, radius: float, power: float) -> void:
	var d := bounds_c.distance_to(pos)
	if d > radius + bounds_r:
		return
	if not dead and d < radius:
		var f := 1.0 - d / radius
		health -= power * f * 1.3
		dmg_acc += power * f
		knock += (bounds_c - pos).normalized() * f * 7.0
	blast_parts(pos, radius)
	if not dead and health <= 0.0:
		die((bounds_c - pos).normalized() * 8.0, by_name.chest)


func die(impulse: Vector3, at: Seg) -> void:
	if dead:
		return
	dead = true
	health = 0.0
	surrendering = false
	panicking = false
	G.kills += 1
	disarm_drop(impulse * 0.1)
	_label.visible = false
	if not by_name.head.gone:
		_cry("die", 0.0)
	for other in G.npcs:
		if other != self and not other.dead:
			other.ally_event = true
	ragdoll()
	if at != null and not at.gone and at.body != null and is_instance_valid(at.body):
		at.body.apply_central_impulse((impulse * 2.2).limit_length(45.0))
	var floor_y := G.world.ground_height(global_position.x, global_position.z, global_position.y + 0.5, 0.05)
	if floor_y > -100.0:
		G.gore.splat(Vector3(global_position.x, floor_y, global_position.z), Vector3.UP, randf_range(0.8, 1.3), true)


func on_grabbed(_s: Seg) -> void:
	if dead:
		return
	held_t = 0.15
	say("grab", true)
	fear = minf(1.0, fear + 0.3)


func held_pull(_s: Seg, pull: Vector3) -> void:
	if dead:
		return
	held_t = 0.12
	global_position += Vector3(pull.x, 0, pull.z) * 0.06


func on_released(_s: Seg, velocity: Vector3) -> void:
	if not dead and velocity.length() > 2.0:
		knock += Vector3(velocity.x, 0, velocity.z) * 0.8
