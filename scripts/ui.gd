class_name GameUI
extends Node3D
## Floating menu: point with the right hand and pull the trigger.

var open := false
var page := "main"
var hover := -1
var buttons: Array = []

var _panel: Node3D
var _laser: MeshInstance3D
var _dot: MeshInstance3D


func _ready() -> void:
	_panel = Node3D.new()
	_panel.visible = false
	add_child(_panel)
	_laser = Mats.box(Vector3(0.003, 0.003, 1.0), Mats.overlay(Color(1.0, 0.4, 0.3, 0.9), 90))
	_laser.visible = false
	add_child(_laser)
	_dot = Mats.box(Vector3(0.014, 0.014, 0.004), Mats.overlay(Color(1, 1, 1, 1), 95))
	_dot.visible = false
	add_child(_dot)


func toggle() -> void:
	open = not open
	_panel.visible = open
	_laser.visible = open
	_dot.visible = false
	if open:
		var fwd := G.player.head_fwd
		_panel.global_position = G.player.head_pos() + fwd * 1.15 + Vector3(0, -0.1, 0)
		_panel.global_basis = Basis.looking_at(fwd, Vector3.UP)
		show_page("main")


func _label(text: String, size: int, at: Vector3, color := Color.WHITE) -> void:
	var l := Mats.label(text, size, color)
	l.position = at
	l.no_depth_test = true
	l.render_priority = 66
	l.outline_render_priority = 65
	_panel.add_child(l)


func _quad(size: Vector2, at: Vector3, color: Color, priority: int) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = size
	mi.mesh = q
	mi.material_override = Mats.overlay(color, priority)
	mi.position = at
	_panel.add_child(mi)
	return mi


## items: [[text, callable], ...] laid out in columns.
func _build(title: String, items: Array, columns: int, note := "") -> void:
	for ch in _panel.get_children():
		_panel.remove_child(ch)
		ch.queue_free()
	buttons = []
	var rows := ceili(float(items.size()) / columns)
	var width: float = [0.7, 0.52, 0.36][columns - 1]
	var total := columns * width + (columns - 1) * 0.025
	var height := 0.2 + rows * 0.098 + (0.07 if note != "" else 0.0)
	_quad(Vector2(maxf(total, 0.8) + 0.08, height), Vector3(0, 0, -0.002), Color(0.05, 0.02, 0.025, 0.93), 50)
	var top := height / 2.0
	_label(title, 56, Vector3(0, top - 0.065, 0), Color(1.0, 0.45, 0.4))
	for i in items.size():
		var col := i % columns
		@warning_ignore("integer_division")
		var row := i / columns
		var at := Vector3(-total / 2.0 + width / 2.0 + col * (width + 0.025), top - 0.17 - row * 0.098, 0)
		var q := _quad(Vector2(width, 0.084), at, Color(0.24, 0.08, 0.09, 0.96), 55)
		_label(items[i][0], 36, at)
		buttons.append({"c": Vector2(at.x, at.y), "h": Vector2(width, 0.084) / 2.0, "cb": items[i][1], "q": q})
	if note != "":
		_label(note, 28, Vector3(0, -top + 0.045, 0), Color(0.75, 0.75, 0.8))


func show_page(p: String) -> void:
	page = p
	hover = -1
	var back := ["< Назад", show_page.bind("main")]
	match p:
		"main":
			_build("МЯСОРУБКА", [["Карты", show_page.bind("maps")], ["Враги", show_page.bind("enemies")],
				["Оружие", show_page.bind("weapons")], ["Настройки", show_page.bind("settings")], ["Продолжить", toggle]], 1)
		"maps":
			var items: Array = []
			for i in Maps.NAMES.size():
				items.append([Maps.NAMES[i], G.main.load_map.bind(i)])
			items.append(back)
			_build("КАРТЫ", items, 2)
		"enemies":
			_build("ВРАГИ", [["+ Обычный", _add.bind("grunt")], ["+ Ножевик", _add.bind("knifer")], ["+ Стрелок", _add.bind("gunner")],
				["+ Громила", _add.bind("brute")], ["Волна из 5", _wave], ["Убрать всех", _clear],
				["Держать: %d" % G.enemy_count, _cycle_count], ["Мирные: %s" % ("да" if G.peaceful else "нет"), _peace], back], 2)
		"weapons":
			var items: Array = []
			for id in Weapon.DATA:
				items.append([Weapon.DATA[id].name, _give.bind(id)])
			items.append(back)
			_build("ОРУЖИЕ (в правую руку)", items, 3)
		"settings":
			var brain := "мозг NPC: компьютер %s" % G.brain.server_ip if G.brain.connected() else "мозг NPC: в шлеме"
			_build("НАСТРОЙКИ", [["Стик вбок: %s" % ("шаг" if G.stick_strafe else "поворот"), _strafe],
				["Хват: %s" % ("переключать" if G.grip_toggle else "держать"), _toggle_grip],
				["Крови: %s" % ["мало", "средне", "МАКС"][G.gore_level], _gore], ["Вылечиться", _heal],
				["Убрать кровь", _wash], back], 1, brain)


func _add(kind: String) -> void:
	G.main.spawn_npc(kind)


func _wave() -> void:
	for i in 5:
		G.main.spawn_npc()


func _clear() -> void:
	G.enemy_count = 0
	G.main.clear_npcs()
	show_page("enemies")


func _cycle_count() -> void:
	G.enemy_count = {0: 1, 1: 3, 3: 5, 5: 0}.get(G.enemy_count, 3)
	show_page("enemies")


func _peace() -> void:
	G.peaceful = not G.peaceful
	show_page("enemies")


func _give(id: String) -> void:
	G.main.give(id)
	toggle()


func _strafe() -> void:
	G.stick_strafe = not G.stick_strafe
	show_page("settings")


func _toggle_grip() -> void:
	G.grip_toggle = not G.grip_toggle
	show_page("settings")


func _gore() -> void:
	G.gore_level = (G.gore_level + 1) % 3
	show_page("settings")


func _heal() -> void:
	G.player.health = 100.0
	for a in G.player.arms:
		a.reattach()


func _wash() -> void:
	G.gore.clear()


func click() -> void:
	if hover >= 0 and hover < buttons.size():
		G.sfx.play("click", G.player.head_pos() + G.player.head_fwd * 0.5, -4.0)
		G.player.haptic(1, 0.6, 0.04)
		var cb: Callable = buttons[hover].cb
		cb.call()


func tick() -> void:
	if not open:
		return
	var from := G.player.grip_xf(1).origin
	var dir := -G.player.aim_basis(1).z
	var lo := _panel.to_local(from)
	var ld := _panel.global_basis.inverse() * dir
	var length := 2.5
	hover = -1
	var on_panel := false
	if ld.z < -0.02:
		var t := -lo.z / ld.z
		var p := lo + ld * t
		if t > 0.0 and t < 3.0:
			length = t
			on_panel = true
			for i in buttons.size():
				var b: Dictionary = buttons[i]
				if absf(p.x - b.c.x) < b.h.x and absf(p.y - b.c.y) < b.h.y:
					hover = i
	for i in buttons.size():
		var mat: StandardMaterial3D = buttons[i].q.material_override
		mat.albedo_color = Color(0.62, 0.14, 0.12, 0.98) if i == hover else Color(0.24, 0.08, 0.09, 0.96)
	var basis := Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT)
	_laser.global_transform = Transform3D(basis.scaled_local(Vector3(1, 1, length)), from + dir * length * 0.5)
	_dot.visible = on_panel
	if on_panel:
		_dot.global_transform = Transform3D(_panel.global_basis, from + dir * length)
