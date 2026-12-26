class_name Main
extends Node3D
## Starts VR, owns the world, the enemies and the weapons.

var debris: Node3D
var npc_root: Node3D
var weapon_root: Node3D
var slots: Array = []
var spawn_t := 2.5


func _ready() -> void:
	G.main = self
	Models.ensure()
	G.sfx = Sfx.new()
	add_child(G.sfx)
	G.world = World.new()
	add_child(G.world)
	debris = Node3D.new()
	add_child(debris)
	npc_root = Node3D.new()
	add_child(npc_root)
	weapon_root = Node3D.new()
	add_child(weapon_root)
	G.gore = Gore.new()
	add_child(G.gore)
	G.brain = Brain.new()
	add_child(G.brain)
	G.player = Player.new()
	add_child(G.player)
	G.ui = GameUI.new()
	add_child(G.ui)

	var xr := XRServer.find_interface("OpenXR")
	if xr != null and xr.is_initialized():
		G.player.xr_active = true
		G.brain.search = true
		get_viewport().use_xr = true
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		xr.connect("session_begun", _on_session_begun)
	else:
		G.player.cam.position = Vector3(0, 1.65, 0)
		G.player.cam.make_current()
	load_map(0)

	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--test="):
			var test: Node = load("res://scripts/testing.gd").new()
			test.scenario = arg.get_slice("=", 1)
			add_child(test)


func _on_session_begun() -> void:
	var xr := XRServer.find_interface("OpenXR")
	var rate: float = xr.get("display_refresh_rate")
	if rate < 1.0:
		rate = 72.0
	Engine.physics_ticks_per_second = int(rate)


func load_map(id: int) -> void:
	for a in G.player.arms:
		a.held = null
		a.support = null
		a.grab = null
		a.grab_seg = null
		a.carried = null
		a.reattach()
	clear_npcs()
	for w in G.weapons:
		w.queue_free()
	G.weapons.clear()
	for ch in debris.get_children():
		ch.queue_free()
	G.gore.clear()
	G.world.build(id)
	slots = []
	for rack in G.world.racks:
		var kinds: Array = rack.kinds
		var turn := Basis(Vector3.UP, rack.yaw)
		for i in kinds.size():
			var slot := {"pos": rack.pos + turn * Vector3((i - (kinds.size() - 1) * 0.5) * 0.262, 0, 0), "yaw": rack.yaw, "kind": kinds[i], "weapon": null, "timer": 0.0}
			slots.append(slot)
			_fill(slot)
	G.player.spawn()
	spawn_t = 3.0
	if G.ui.open:
		G.ui.toggle()


func clear_npcs() -> void:
	for n in G.npcs:
		if n.weapon != null:
			remove_weapon(n.weapon)
		n.destroy()
	G.npcs.clear()


func _fill(slot: Dictionary) -> void:
	var kind: String = slot.kind
	var mid: float = Weapon.DATA[kind].mid
	var turn := Basis(Vector3.UP, slot.yaw)
	var basis := turn
	var lift := 0.055
	if kind != "grenade":
		basis = turn * Basis(Vector3.FORWARD, PI / 2.0)
		lift = 0.035
	var at: Vector3 = slot.pos + turn * Vector3(0, lift, -mid)
	var w := spawn_weapon(kind, Transform3D(basis, at))
	w.slot = slot
	slot.weapon = w


func spawn_weapon(kind: String, xf: Transform3D) -> Weapon:
	var w := Weapon.new().setup(kind)
	weapon_root.add_child(w)
	w.global_transform = xf
	G.weapons.append(w)
	if G.weapons.size() > 40:
		for old in G.weapons:
			if old.arm == null and old.npc == null and old.slot.is_empty() and old != w:
				remove_weapon(old)
				break
	return w


func remove_weapon(w: Weapon) -> void:
	if w.arm != null:
		w.arm.held = null
	if w.npc != null:
		w.npc.weapon = null
	if not w.slot.is_empty():
		w.slot.weapon = null
		w.slot.timer = 3.0
		w.slot = {}
	G.weapons.erase(w)
	w.queue_free()


## Puts a fresh weapon into the right hand (from the menu).
func give(kind: String) -> void:
	var arm: Arm = G.player.arms[1] if G.player.arms[1].attached else G.player.arms[0]
	if not arm.attached:
		return
	if arm.held != null:
		remove_weapon(arm.held)
	arm.take(spawn_weapon(kind, Transform3D(Basis(), arm.hand_xf.origin)))


func spawn_npc(kind := "", at := Vector3.INF) -> Npc:
	var alive := 0
	for n in G.npcs:
		if not n.dead:
			alive += 1
	if alive >= 8:
		return null
	if kind == "":
		kind = ["grunt", "grunt", "knifer", "gunner", "brute"].pick_random()
	if at == Vector3.INF:
		var spots := G.world.spawns.duplicate()
		var player_at := G.player.feet_pos()
		spots.sort_custom(func(a, b): return a.distance_squared_to(player_at) > b.distance_squared_to(player_at))
		at = spots[randi() % mini(3, spots.size())]
		at += Vector3(randf_range(-0.6, 0.6), 0, randf_range(-0.6, 0.6))
		at = G.world.resolve_circle(at, 0.35, 0.3, 1.7)
	var npc := Npc.new()
	npc_root.add_child(npc)
	npc.setup(kind, at)
	G.npcs.append(npc)
	return npc


## Nearest thing a bullet meets. by_player: may hit enemies; otherwise may hit the player.
func trace(from: Vector3, dir: Vector3, max_d: float, by_player: bool) -> Dictionary:
	var best := max_d
	var res := {"kind": "", "point": from + dir * max_d}
	var wall := G.world.raycast(from, dir, max_d)
	if not wall.is_empty():
		best = wall.t
		res = {"kind": "world", "point": wall.point, "normal": wall.normal}
	var end := from + dir * best
	var targets: Array = []   # [a, b, radius, info]
	if by_player:
		for n in G.npcs:
			if Geometry3D.get_closest_point_to_segment(n.bounds_c, from, end).distance_to(n.bounds_c) > n.bounds_r:
				continue
			for s in n.segs:
				if not s.gone:
					targets.append([s.ga, s.gb, s.r, {"kind": "npc", "npc": n, "seg": s}])
	else:
		var pl := G.player
		var head := pl.head_pos()
		var me := {"kind": "player", "arm": -1}
		targets.append([head, head + Vector3(0, -0.02, 0), 0.12, me])
		targets.append([head + Vector3(0, -0.25, 0), head + Vector3(0, -0.62, 0), 0.17, me])
		targets.append([head + Vector3(0, -0.65, 0), pl.feet_pos() + Vector3(0, 0.15, 0), 0.13, me])
		for a in pl.arms:
			if a.attached:
				var info := {"kind": "player", "arm": a.index}
				targets.append([a.shoulder, a.elbow, 0.05, info])
				targets.append([a.elbow, a.wrist, 0.045, info])
	for t in targets:
		var cp := Geometry3D.get_closest_points_between_segments(from, end, t[0], t[1])
		var miss := cp[0].distance_to(cp[1])
		var r: float = t[2]
		if miss >= r:
			continue
		var at := maxf(0.0, from.distance_to(cp[0]) - sqrt(r * r - miss * miss))
		if at < best:
			best = at
			res = t[3].duplicate()
			res.point = from + dir * at
	return res


func explode(pos: Vector3, radius: float, power: float) -> void:
	G.gore.explosion(pos)
	G.sfx.play("boom", pos, 8.0)
	for n in G.npcs.duplicate():
		n.blast(pos, radius, power)
	var chest := G.player.chest_pos()
	var d := minf(chest.distance_to(pos), G.player.head_pos().distance_to(pos))
	if d < radius and G.world.raycast(pos, (chest - pos).normalized(), maxf(0.05, chest.distance_to(pos) - 0.1)).is_empty():
		var arm := randi() % 2 if randf() < 0.45 else -1
		G.player.damage((1.0 - d / radius) * 65.0, pos, arm)
	for w in G.weapons:
		if w.arm == null and w.npc == null and w.slot.is_empty():
			var dist: float = w.global_position.distance_to(pos)
			if dist < radius:
				w.drop((w.global_position - pos).normalized() * (1.0 - dist / radius) * 9.0 + Vector3(0, 3, 0), Vector3(8, 5, 2))
	for c in G.gore.chunks:
		var away: Vector3 = c.node.global_position - pos
		if away.length() < radius:
			c.vel += away.normalized() * (1.0 - away.length() / radius) * 8.0 + Vector3(0, 2.5, 0)
			c.rest = false


func _physics_process(dt: float) -> void:
	G.player.tick(dt)
	for n in G.npcs.duplicate():
		n.tick(dt)
	for w in G.weapons.duplicate():
		if is_instance_valid(w) and not w.is_queued_for_deletion():
			w.tick(dt)
	G.gore.tick(dt)
	_keep_enemies(dt)
	for slot in slots:
		if slot.weapon == null:
			slot.timer -= dt
			if slot.timer <= 0.0:
				_fill(slot)


func _keep_enemies(dt: float) -> void:
	var alive := 0
	var corpses: Array = []
	var parts := 0
	for n in G.npcs:
		parts += n.bodies.size()
		if n.dead:
			corpses.append(n)
		else:
			alive += 1
	if corpses.size() > 4 or parts > 70:
		var oldest: Npc = null
		for n in corpses:
			if oldest == null or n.dead_t > oldest.dead_t:
				oldest = n
		if oldest != null and oldest.dead_t > 1.0:
			for a in G.player.arms:
				if a.grab == oldest:
					a.grab = null
					a.grab_seg = null
			G.npcs.erase(oldest)
			oldest.destroy()
	spawn_t -= dt
	if alive < G.enemy_count and spawn_t <= 0.0 and not G.player.dead:
		spawn_npc()
		spawn_t = 2.5


func _process(dt: float) -> void:
	G.player.frame(dt)
	G.ui.tick()
