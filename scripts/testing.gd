extends Node
## Desktop test scenarios with screenshots:  godot --path . --xr-mode off -- --test=NAME --out=DIR

var scenario := ""
var out := "res://shots/"
var spectator: Camera3D


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out = arg.get_slice("=", 1) + "/"
	DirAccess.make_dir_recursive_absolute(out)
	spectator = Camera3D.new()
	spectator.fov = 60.0
	add_child(spectator)
	_run.call_deferred()


func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func shot(id: String) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + id + ".png")


func view(from: Vector3, to: Vector3, id: String) -> void:
	spectator.global_position = from
	spectator.look_at(to)
	spectator.make_current()
	await frames(2)
	await shot(id)
	G.player.cam.make_current()


func look(pitch: float, yaw := 0.0) -> void:
	G.player.cam.rotation = Vector3(pitch, yaw, 0)


## Hand position relative to the play space; fingers point forward unless a basis is given.
func hand(h: int, pos: Vector3, basis := Basis.IDENTITY) -> void:
	G.player.set_fake_hand(h, pos, basis)


func stand(at: Vector3) -> void:
	G.player.origin.global_position = at - G.player.origin.global_basis * Vector3(G.player.cam.position.x, 0, G.player.cam.position.z)


func foe(kind: String, at: Vector3) -> Npc:
	return G.main.spawn_npc(kind, at)


func say(text: String) -> void:
	print("TEST ", text)


func _run() -> void:
	G.enemy_count = 0
	G.main.clear_npcs()
	await frames(3)
	G.player._hint_t = 0.0
	G.player._hint.visible = false
	await call("_t_" + scenario)
	say("done")
	get_tree().quit()


func _t_maps() -> void:
	for i in Maps.NAMES.size():
		G.main.load_map(i)
		G.peaceful = true
		G.player._hint_t = 0.0
		G.player._hint.visible = false
		look(-0.12)
		var s: Vector3 = G.world.player_spawn
		foe("grunt", s + Vector3(-0.8, 0, -3.0))
		foe("brute", s + Vector3(1.0, 0, -3.6))
		await frames(30)
		await shot("map%d_play" % i)
		await view(s + Vector3(7.5, 7.0, 5.0), s + Vector3(0, 0, -5), "map%d_top" % i)


func _t_people() -> void:
	G.peaceful = true
	stand(Vector3(0, 0, 3))
	var kinds := ["grunt", "knifer", "gunner", "brute"]
	for i in 4:
		foe(kinds[i], Vector3(-1.8 + i * 1.2, 0, 0.6))
	await frames(40)
	look(-0.2)
	await shot("people")
	await view(Vector3(0.3, 1.5, 2.0), Vector3(0, 1.1, 0.6), "people_close")
	await view(Vector3(-1.8, 1.75, 1.35), Vector3(-1.8, 1.55, 0.6), "face")


func _t_arms() -> void:
	stand(Vector3(0, 0, 3))
	look(-0.55)
	hand(0, Vector3(-0.2, 1.22, -0.38))
	hand(1, Vector3(0.2, 1.22, -0.38))
	await frames(20)
	await shot("arms_own_view")
	await view(Vector3(1.6, 1.7, 2.6), Vector3(0, 1.25, 2.8), "arms_side")
	say("swivel free: %.2f %.2f" % [G.player.arms[0].swivel, G.player.arms[1].swivel])
	G.main.give("pistol")
	look(-0.1)
	hand(1, Vector3(0.12, 1.42, -0.5))
	await frames(20)
	await shot("arms_pistol")
	# a wall right where the elbow would be
	look(-0.5)
	var wall_x := 10.75
	stand(Vector3(wall_x, 0, 3))
	G.player.cam.position.x = 0.0
	stand(Vector3(wall_x, 0, 3))
	hand(1, Vector3(0.08, 1.25, -0.4))
	await frames(40)
	var a: Arm = G.player.arms[1]
	say("near wall: swivel %.2f elbow x %.3f (wall at 11.0) blocked=%s" % [a.swivel, a.elbow.x, str(a.elbow_blocked)])
	await view(Vector3(9.8, 2.1, 4.1), Vector3(10.8, 1.2, 2.8), "arms_wall")
	stand(Vector3(10.95, 0, 3))
	hand(1, Vector3(0.0, 1.25, -0.2))
	await frames(40)
	say("in wall: swivel %.2f elbow x %.3f blocked=%s" % [a.swivel, a.elbow.x, str(a.elbow_blocked)])
	# boxed in from every side: the elbow has nowhere to turn, so it just stays
	stand(Vector3(0, 0, 3))
	hand(1, Vector3(0.2, 1.22, -0.38))
	await frames(30)
	var before := a.swivel
	var trap := AABB(a.elbow - Vector3.ONE * 0.7, Vector3.ONE * 1.4)
	G.world.boxes.append(trap)
	for i in 10:          # solver only, without a physics step that would push the player out of the box
		a._solve(1.0 / 72.0, Basis.IDENTITY)
	say("boxed in: swivel %.2f -> %.2f blocked=%s" % [before, a.swivel, str(a.elbow_blocked)])
	G.world.boxes.erase(trap)
	# a heavy blow to the arm takes it off
	stand(Vector3(0, 0, 3))
	await frames(10)
	G.player.damage(50.0, a.elbow + Vector3(1, 0, 0), 1)
	await frames(40)
	say("after a blow: attached=%s hp=%.0f" % [str(a.attached), G.player.health])
	look(-0.65)
	await shot("arms_lost")
	await view(Vector3(0.9, 1.6, 2.3), Vector3(0.1, 1.2, 3.0), "arms_lost_side")


func _t_gore() -> void:
	G.peaceful = true
	stand(Vector3(0, 0, 3))
	look(-0.22)
	var n := foe("grunt", Vector3(0, 0, 1.95))
	await frames(20)
	await shot("gore0")
	G.main.give("katana")
	# swing through the raised forearm, then the neck
	for pass_i in 2:
		var y := 1.12 if pass_i == 0 else 1.56
		hand(1, Vector3(0.62, y, -0.4), Basis(Vector3.FORWARD, -PI / 2.0))
		await frames(12)
		for i in 9:
			hand(1, Vector3(0.62 - i * 0.14, y, -0.4 - 0.12 * sin(i / 8.0 * PI)), Basis(Vector3.FORWARD, -PI / 2.0))
			await frames(1)
		await frames(10)
		say("after swing %d: health %.0f dead=%s arms=%s bodies=%d" % [pass_i, n.health, str(n.dead), str(n.arm_lost), n.bodies.size()])
		await shot("gore%d" % (pass_i + 1))
	await frames(70)
	look(-0.6)
	await shot("gore3_floor")
	await view(Vector3(1.3, 1.6, 2.9), Vector3(0, 0.4, 1.7), "gore3_side")


func _t_cuts() -> void:
	G.peaceful = true
	stand(Vector3(0, 0, 3.2))
	var a := foe("grunt", Vector3(-1.0, 0, 1.2))
	var b := foe("knifer", Vector3(0.0, 0, 1.2))
	var c := foe("grunt", Vector3(1.0, 0, 1.2))
	await frames(10)
	var s: NpcBody.Seg = a.by_name.r_fore
	a.hit(s, (s.ga + s.gb) * 0.5, Vector3(-1, 0, 0), 90.0, "cut", 3.0)
	s = a.by_name.l_thigh
	a.hit(s, (s.ga + s.gb) * 0.5, Vector3(1, 0, 0), 120.0, "cut", 3.0)
	s = b.by_name.abdomen
	b.hit(s, s.ga + Vector3(0, 0.09, 0.11), Vector3(1, 0, 0), 200.0, "cut", 3.0)
	s = c.by_name.head
	c.hit(s, (s.ga + s.gb) * 0.5 + Vector3(0, 0, 0.1), Vector3(0, 0, -1), 130.0, "pellet", 3.0)
	await frames(12)
	look(-0.3)
	await shot("cuts_a")
	await view(Vector3(0.1, 1.5, 2.6), Vector3(0, 0.95, 1.2), "cuts_close")
	await frames(110)
	say("a dead=%s leg=%s arms=%s; b dead=%s; c dead=%s" % [str(a.dead), str(a.leg_lost), str(a.arm_lost), str(b.dead), str(c.dead)])
	await view(Vector3(1.6, 1.9, 3.0), Vector3(0, 0.2, 1.2), "cuts_later")


func _t_inside() -> void:
	G.peaceful = true
	stand(Vector3(0, 0, 3.2))
	var a := foe("grunt", Vector3(-0.75, 0, 1.6))
	var b := foe("brute", Vector3(0.1, 0, 1.6))
	var c := foe("grunt", Vector3(1.0, 0, 1.6))
	await frames(20)
	# torn open chest and belly, a severed arm, a body cut in two
	a.health = 100000.0
	a.max_health = 100000.0
	for k in 3:
		a.hit(a.by_name.chest, a.by_name.chest.ga + Vector3(-0.05 + k * 0.05, 0.07, 0.2), Vector3(0, 0, -1), 45.0, "pellet", 0.1)
	for k in 2:
		a.hit(a.by_name.abdomen, a.by_name.abdomen.ga + Vector3(0.02 - k * 0.05, 0.05, 0.2), Vector3(0, 0, -1), 45.0, "pellet", 0.1)
	b.sever(b.by_name.l_upper, Vector3(-2, 1, 1))
	await frames(90)
	say("a stands: %s" % str(not a.dead))
	var chest: Vector3 = a.by_name.chest.node.global_position + Vector3(0, 0.06, 0)
	b.visible = false
	c.visible = false
	await view(chest + Vector3(0.1, 0.1, 0.58), chest + Vector3(0, -0.06, 0), "open_chest")
	b.visible = true
	c.visible = true
	await view(Vector3(0.95, 1.6, 2.35), Vector3(0.3, 1.3, 1.6), "shoulder")
	c.cut_through(c.by_name.abdomen, 0.07, Vector3(0, 2.5, -2.0))
	await frames(100)
	var lower: Vector3 = c.by_name.abdomen.node.global_transform * Vector3(0, 0.07, 0)
	var out: Vector3 = c.by_name.abdomen.node.global_basis.y
	await view(lower + out * 0.45 + Vector3(0, 0.35, 0), lower, "halves_lower")
	var upper: Vector3 = c.by_name.chest.node.global_position
	var down: Vector3 = -c.by_name.chest.node.global_basis.y
	await view(upper + down * 0.6 + Vector3(0, 0.4, 0), upper, "halves_upper")
	say("cut at %s / %s" % [str(lower), str(upper)])


## Everything inside a person, without the skin.
func _t_xray() -> void:
	G.peaceful = true
	stand(Vector3(0, 0, 6))
	var root := Node3D.new()
	G.main.add_child(root)
	root.global_position = Vector3(0, 0.05, 2.0)
	var at := {}
	var t0 := Time.get_ticks_msec()
	for part in NpcBody.OFFSETS:
		var parent: String = {"pelvis": "", "abdomen": "pelvis", "chest": "abdomen", "head": "chest", "l_upper": "chest", "r_upper": "chest",
			"l_fore": "l_upper", "r_fore": "r_upper", "l_thigh": "pelvis", "r_thigh": "pelvis", "l_shin": "l_thigh", "r_shin": "r_thigh"}[part]
		at[part] = NpcBody.OFFSETS[part] + (at[parent] if parent != "" else Vector3.ZERO)
		var mi := Mats.model("in_" + part, Mats.wet())
		root.add_child(mi)
		mi.position = at[part]
	say("inner meshes built in %d ms" % (Time.get_ticks_msec() - t0))
	await frames(10)
	await view(Vector3(0, 1.0, 0.05), Vector3(0, 0.92, 2.0), "xray_full")
	await view(Vector3(0.05, 1.3, 1.2), Vector3(0, 1.2, 2.0), "xray_torso")
	await view(Vector3(0.2, 1.72, 1.45), Vector3(0, 1.6, 2.0), "xray_head")
	await view(Vector3(0.36, 1.92, 2.22), Vector3(0, 1.64, 2.0), "xray_skull")
	var keys := ["brain", "heart", "liver", "lung", "stomach", "kidney", "guts", "skull_a", "jaw", "bone", "eye"]
	root.visible = false
	var shelf := Node3D.new()
	G.main.add_child(shelf)
	for k in keys.size():
		var mi := Mats.model(keys[k], Mats.wet())
		shelf.add_child(mi)
		@warning_ignore("integer_division")
		mi.global_position = Vector3((k % 6) * 0.24 - 0.6, 1.35 - (k / 6) * 0.3, 2.0)
	await view(Vector3(0, 1.22, 0.95), Vector3(0, 1.2, 2.0), "chunks")


## Arms and legs held in extreme positions, to look for gaps and spikes at the joints.
func _t_pose() -> void:
	G.peaceful = true
	stand(Vector3(0, 0, 5))
	var kinds := ["grunt", "brute", "knifer", "gunner"]
	var poses := [Vector3(1.4, 0, -0.3), Vector3(2.55, 0, -0.35), Vector3(0.15, 0, -1.6), Vector3(-0.8, 0, -0.2)]
	var list: Array = []
	for i in 4:
		list.append(foe(kinds[i], Vector3(-1.8 + i * 1.2, 0, 1.5)))
	await frames(30)
	for i in 4:
		var n: Npc = list[i]
		G.npcs.erase(n)          # no more updates: the pose stays as set here
		n.look_at(Vector3(n.global_position.x, n.global_position.y, 6))
		var p: Vector3 = poses[i]
		n.by_name.l_upper.node.rotation = p
		n.by_name.r_upper.node.rotation = Vector3(p.x, -p.y, -p.z)
		n.by_name.l_thigh.node.rotation = Vector3(0.7, 0, 0)
		n.by_name.r_thigh.node.rotation = Vector3(-0.5, 0, 0)
		n.by_name.l_shin.node.rotation = Vector3(-0.6, 0, 0)
		n.by_name.l_fore.node.rotation = Vector3(0.7, 0, 0)
	await frames(5)
	await view(Vector3(-1.5, 1.35, 3.0), Vector3(-1.2, 1.15, 1.5), "pose_a")
	await view(Vector3(1.5, 1.35, 3.0), Vector3(1.2, 1.15, 1.5), "pose_b")
	await view(Vector3(-3.4, 1.4, 2.2), Vector3(-1.8, 1.0, 1.5), "pose_side")
	await view(Vector3(-0.6, 0.6, 2.5), Vector3(-0.6, 0.9, 1.5), "pose_low")


## The enemies' brains running in brain/server.py on this computer (start it first).
func _t_server() -> void:
	G.brain.server_ip = "127.0.0.1"
	G.brain.search = true
	stand(Vector3(0, 0, 3))
	var n := foe("grunt", Vector3(0, 0, 0.5))
	foe("brute", Vector3(2.0, 0, -0.5))
	var heard: Array = []
	for step in 90:
		await frames(8)
		if step % 15 == 10 and not n.dead:
			n.hit(n.segs[2], (n.segs[2].ga + n.segs[2].gb) * 0.5, Vector3(0, 0, -1), 8.0, "bullet", 1.0)
		G.player.health = 100.0
	say("server: connected=%s remote_brains=%d" % [str(G.brain.connected()), G.brain._remote.size()])


## How long the heavy one-off actions take (milliseconds on this computer).
func _t_perf() -> void:
	G.peaceful = true
	stand(Vector3(0, 0, 4))
	var t := Time.get_ticks_usec()
	var list: Array = []
	for i in 4:
		list.append(foe("grunt", Vector3(-1.8 + i * 1.2, 0, 1.0)))
	say("spawn x4: %.1f ms" % ((Time.get_ticks_usec() - t) / 1000.0))
	await frames(20)
	for job in [["chest", 0], ["abdomen", 1]]:
		var n: Npc = list[job[1]]
		var s: NpcBody.Seg = n.by_name[job[0]]
		t = Time.get_ticks_usec()
		n.cut_through(s, (s.a.y + s.b.y) * 0.5)
		say("cut %s: %.1f ms" % [job[0], (Time.get_ticks_usec() - t) / 1000.0])
		await frames(5)
	var m: Npc = list[2]
	t = Time.get_ticks_usec()
	m.burst_head(m.by_name.head, Vector3(0, 0, -1))
	say("burst head: %.1f ms" % ((Time.get_ticks_usec() - t) / 1000.0))
	await frames(5)
	var k: Npc = list[3]
	t = Time.get_ticks_usec()
	k._rip(k.by_name.chest, Vector3(0.05, 0.05, -0.1), 0.08)
	say("tear a hole: %.1f ms" % ((Time.get_ticks_usec() - t) / 1000.0))
	t = Time.get_ticks_usec()
	k.sever(k.by_name.l_upper)
	say("sever arm: %.1f ms" % ((Time.get_ticks_usec() - t) / 1000.0))
	await frames(5)


func _t_boom() -> void:
	G.peaceful = true
	stand(Vector3(0, 0, 4))
	look(-0.25)
	for i in 5:
		foe(["grunt", "gunner", "brute", "knifer", "grunt"][i], Vector3(-1.6 + i * 0.8, 0, 0.5 + (i % 2) * 0.5))
	await frames(15)
	G.main.explode(Vector3(0, 0.9, 1.1), 3.6, 180.0)
	await frames(5)
	await shot("boom0")
	await frames(60)
	await shot("boom1")
	await view(Vector3(2.0, 2.4, 3.2), Vector3(0, 0, 0.8), "boom2")


func _t_fight() -> void:
	stand(Vector3(0, 0, 5))
	look(-0.1)
	hand(0, Vector3(-0.25, 1.0, -0.15))
	hand(1, Vector3(0.25, 1.0, -0.15))
	var list: Array = []
	for i in 4:
		list.append(foe(["grunt", "knifer", "gunner", "brute"][i], Vector3(-4.5 + i * 3.0, 0, -2.5)))
	for step in 14:
		await frames(72)
		var line := "t=%ds hp=%.0f arms=%s |" % [step + 1, G.player.health, str([G.player.arms[0].attached, G.player.arms[1].attached])]
		for n in list:
			if is_instance_valid(n):
				var d: float = n.global_position.distance_to(G.player.feet_pos())
				line += " %s/%s d=%.1f mv=%.1f atk=%.1f surr=%s run=%s |" % [n.kind, n.brain_name, d, n.out[0], n.out[2], str(n.surrendering), str(n.panicking)]
		say(line)
		if step == 4:
			await shot("fight5")
			look(-0.6)
			await shot("fight5_down")
			look(-0.1)
	await shot("fight_end")


func _t_menu() -> void:
	stand(Vector3(0, 0, 4))
	hand(1, Vector3(0.18, 1.3, -0.35))
	await frames(5)
	G.player.button(1, "b", true)
	G.player.button(1, "b", false)
	await frames(10)
	await shot("menu_main")
	for p in ["weapons", "enemies", "settings", "maps"]:
		G.ui.show_page(p)
		await frames(5)
		await shot("menu_" + p)


## Random play on every map, to shake out script errors.
func _t_soak() -> void:
	seed(4)
	G.enemy_count = 5
	var keys := Weapon.DATA.keys()
	for map in Maps.NAMES.size():
		G.main.load_map(map)
		G.enemy_count = 5
		G.gore_level = 2
		for i in 6:
			G.main.spawn_npc()
		for step in 70:
			var n: Npc = G.npcs.pick_random() if not G.npcs.is_empty() else null
			if step % 14 == 0:
				G.main.give(keys[(map * 5 + step / 14) % keys.size()])
			if n != null and step % 7 == 3 and not n.dead:
				var at: Vector3 = n.global_position
				stand(at + Vector3(0, 0, randf_range(0.7, 1.3)))
			for h in 2:
				hand(h, Vector3(randf_range(-0.6, 0.6), randf_range(0.6, 1.8), randf_range(-0.8, 0.1)), Basis(Vector3(randf(), randf(), randf()).normalized(), randf_range(-1.5, 1.5)))
				if randf() < 0.12:
					G.player.button(h, "grip", not G.player.arms[h].grip)
				if randf() < 0.3:
					G.player.button(h, "trigger", not G.player.arms[h].trigger)
			G.player.stick = Vector2(randf_range(-1, 1), randf_range(-1, 1))
			if n != null and randf() < 0.35:
				var alive: Array = n.segs.filter(func(x): return not x.gone)
				if not alive.is_empty():
					var s: NpcBody.Seg = alive.pick_random()
					var type: String = ["cut", "stab", "saw", "bullet", "pellet", "blunt"].pick_random()
					n.hit(s, (s.ga + s.gb) * 0.5, Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized(), randf_range(20, 120), type, 4.0)
			if randf() < 0.02:
				G.main.explode(G.player.feet_pos() + Vector3(randf_range(-4, 4), 0.5, randf_range(-4, 4)), 3.6, 170.0)
			if randf() < 0.02:
				G.player.arms[randi() % 2].sever(Vector3(1, 0, 0))
			if G.player.dead:
				G.player.spawn()
			await frames(6)
		say("map %d ok: npcs=%d weapons=%d chunks=%d splats=%d debris=%d nodes=%d kills=%d" % [map, G.npcs.size(), G.weapons.size(), G.gore.chunks.size(),
			G.gore.splats.size(), G.main.debris.get_child_count(), Performance.get_monitor(Performance.OBJECT_NODE_COUNT), G.kills])
