class_name World
extends Node3D
## The current map: merged geometry plus simple box collision.

const STYLE := {"tile": 1.0, "brick": 0.74, "plank": 0.5, "plain": 0.2}

const SHADER := """
shader_type spatial;
render_mode unshaded, cull_back;
uniform vec4 lamp_pos[6];
uniform vec4 lamp_col[6];
uniform int lamps = 0;
uniform float base_light = 0.7;
varying vec3 wp;
varying vec3 wn;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = NORMAL;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec3 c = COLOR.rgb;
	float s = COLOR.a;
	vec2 uv = abs(wn.y) > 0.5 ? wp.xz : (abs(wn.x) > 0.5 ? wp.zy : wp.xy);
	float line = 0.0;
	float vary = 0.0;
	if (s > 0.9) {
		vec2 g = abs(fract(uv) - 0.5);
		line = step(0.482, max(g.x, g.y));
		vary = hash(floor(uv));
	} else if (s > 0.6) {
		vec2 b = uv / vec2(0.55, 0.26);
		b.x += mod(floor(b.y), 2.0) * 0.5;
		vec2 g = abs(fract(b) - 0.5);
		line = max(step(0.465, g.x), step(0.43, g.y));
		vary = hash(floor(b));
	} else if (s > 0.35) {
		vec2 b = uv / vec2(1.3, 0.19);
		b.x += hash(vec2(floor(b.y), 3.0));
		vec2 g = abs(fract(b) - 0.5);
		line = max(step(0.492, g.x), step(0.44, g.y));
		vary = hash(floor(b));
	}
	c *= 0.88 + 0.22 * vary;
	c *= 0.93 + 0.14 * hash(floor(uv * 9.0));
	c *= 1.0 - 0.38 * line;
	if (abs(wn.y) < 0.5) {
		c *= 0.72 + 0.28 * clamp(wp.y / 1.3, 0.0, 1.0);
	}
	float sun = 0.62 + 0.38 * max(dot(wn, normalize(vec3(0.35, 0.85, 0.4))), 0.0) + 0.08 * abs(wn.x);
	vec3 light = vec3(base_light * sun);
	for (int i = 0; i < lamps; i++) {
		vec3 d = lamp_pos[i].xyz - wp;
		float l = length(d);
		float a = max(0.0, 1.0 - l / lamp_pos[i].w);
		light += lamp_col[i].rgb * (a * a) * (0.3 + 0.7 * max(dot(wn, d / max(l, 0.01)), 0.0));
	}
	ALBEDO = c * light;
}
"""

const SKY := """
shader_type sky;
uniform vec3 top : source_color;
uniform vec3 horizon : source_color;
uniform float stars = 0.0;

void sky() {
	float h = clamp(EYEDIR.y, 0.0, 1.0);
	vec3 c = mix(horizon, top, pow(h, 0.55));
	if (stars > 0.0 && EYEDIR.y > 0.04) {
		vec3 p = floor(EYEDIR * 190.0);
		float n = fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
		c += vec3(max(0.0, n - 0.996) * 220.0 * stars);
	}
	COLOR = c;
}
"""

var boxes: Array[AABB] = []
var spawns: Array[Vector3] = []
var racks: Array = []
var lamps: Array = []
var player_spawn := Vector3.ZERO
var player_yaw := 0.0
var kill_y := -6.0
var map_id := 0

var _v := PackedVector3Array()
var _n := PackedVector3Array()
var _c := PackedColorArray()
var _i := PackedInt32Array()
var _body: StaticBody3D
var _mat: ShaderMaterial
var _env: Environment


func build(id: int) -> void:
	for ch in get_children():
		remove_child(ch)
		ch.queue_free()
	boxes = []
	spawns = []
	racks = []
	lamps = []
	_v = PackedVector3Array()
	_n = PackedVector3Array()
	_c = PackedColorArray()
	_i = PackedInt32Array()
	kill_y = -6.0
	player_yaw = 0.0
	map_id = id
	_body = StaticBody3D.new()
	_body.collision_layer = 1
	_body.collision_mask = 0
	add_child(_body)
	var sh := Shader.new()
	sh.code = SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = sh
	Maps.define(self, id)
	_commit()


func _commit() -> void:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = _v
	arr[Mesh.ARRAY_NORMAL] = _n
	arr[Mesh.ARRAY_COLOR] = _c
	arr[Mesh.ARRAY_INDEX] = _i
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = _mat
	add_child(mi)
	var pos := PackedVector4Array()
	var col := PackedVector4Array()
	for l in lamps.slice(0, 6):
		var p: Vector3 = l[0]
		var c: Color = l[1]
		pos.append(Vector4(p.x, p.y, p.z, l[2]))
		col.append(Vector4(c.r, c.g, c.b, 1.0))
	var count := pos.size()
	pos.resize(6)
	col.resize(6)
	_mat.set_shader_parameter("lamp_pos", pos)
	_mat.set_shader_parameter("lamp_col", col)
	_mat.set_shader_parameter("lamps", count)


## Adds a box to the map. style: tile, brick, plank or plain.
func box(center: Vector3, size: Vector3, color: Color, style := "tile", solid := true) -> void:
	var h := size * 0.5
	var col := Color(color.r, color.g, color.b, STYLE[style])
	var faces := [
		[Vector3.RIGHT, Vector3.FORWARD, Vector3.UP], [Vector3.LEFT, Vector3.BACK, Vector3.UP],
		[Vector3.UP, Vector3.RIGHT, Vector3.FORWARD], [Vector3.DOWN, Vector3.RIGHT, Vector3.BACK],
		[Vector3.BACK, Vector3.RIGHT, Vector3.UP], [Vector3.FORWARD, Vector3.LEFT, Vector3.UP],
	]
	for f in faces:
		var n: Vector3 = f[0]
		var u: Vector3 = f[1]
		var w: Vector3 = f[2]
		var base := _v.size()
		var o := center + n * h * n.abs()
		var du := u * u.abs().dot(h)
		var dw := w * w.abs().dot(h)
		for p in [o - du - dw, o + du - dw, o + du + dw, o - du + dw]:
			_v.append(p)
			_n.append(n)
			_c.append(col)
		for k in [0, 2, 1, 0, 3, 2]:
			_i.append(base + k)
	if solid:
		boxes.append(AABB(center - h, size))
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		cs.shape = shape
		cs.position = center
		_body.add_child(cs)


func decor(center: Vector3, size: Vector3, color: Color, style := "plain") -> void:
	box(center, size, color, style, false)


func lamp(pos: Vector3, color: Color, radius: float, bulb := true) -> void:
	lamps.append([pos, color, radius])
	if bulb:
		var mi := Mats.box(Vector3(0.14, 0.14, 0.14), Mats.flat(Color(minf(color.r * 1.6, 1.0), minf(color.g * 1.6, 1.0), minf(color.b * 1.6, 1.0))))
		mi.position = pos
		add_child(mi)


func environment(top: Color, horizon: Color, stars: float, ambient: Color, sun: Color, sun_energy: float, base_light: float, fog := 0.0) -> void:
	var sky_shader := Shader.new()
	sky_shader.code = SKY
	var sm := ShaderMaterial.new()
	sm.shader = sky_shader
	sm.set_shader_parameter("top", top)
	sm.set_shader_parameter("horizon", horizon)
	sm.set_shader_parameter("stars", stars)
	var sky := Sky.new()
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = ambient
	env.ambient_light_energy = 1.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	if fog > 0.0:
		env.fog_enabled = true
		env.fog_light_color = horizon
		env.fog_density = fog
		env.fog_sky_affect = 0.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var light := DirectionalLight3D.new()
	light.light_color = sun
	light.light_energy = sun_energy
	light.rotation = Vector3(deg_to_rad(-52.0), deg_to_rad(32.0), 0.0)
	light.shadow_enabled = false
	add_child(light)
	_mat.set_shader_parameter("base_light", base_light)


# ------------------------------------------------------------------ collision queries

func ground_height(x: float, z: float, from_y: float, radius := 0.12) -> float:
	var best := -1000.0
	for b in boxes:
		var top := b.end.y
		if top > best and top <= from_y and x > b.position.x - radius and x < b.end.x + radius and z > b.position.z - radius and z < b.end.z + radius:
			best = top
	return best


## Pushes a vertical cylinder (between heights y0 and y1) out of the walls.
func resolve_circle(pos: Vector3, radius: float, y0: float, y1: float) -> Vector3:
	var p := pos
	for pass_i in 2:
		for b in boxes:
			if b.end.y <= y0 or b.position.y >= y1:
				continue
			var cx := clampf(p.x, b.position.x, b.end.x)
			var cz := clampf(p.z, b.position.z, b.end.z)
			var dx := p.x - cx
			var dz := p.z - cz
			var d2 := dx * dx + dz * dz
			if d2 >= radius * radius:
				continue
			if d2 > 0.0000001:
				var d := sqrt(d2)
				p.x = cx + dx / d * radius
				p.z = cz + dz / d * radius
			else:
				var left := p.x - b.position.x
				var right := b.end.x - p.x
				var back := p.z - b.position.z
				var front := b.end.z - p.z
				var m := minf(minf(left, right), minf(back, front))
				if m == left:
					p.x = b.position.x - radius
				elif m == right:
					p.x = b.end.x + radius
				elif m == back:
					p.z = b.position.z - radius
				else:
					p.z = b.end.z + radius
	return p


func nearby(p: Vector3, r: float) -> Array[AABB]:
	var out: Array[AABB] = []
	for b in boxes:
		if b.grow(r).has_point(p):
			out.append(b)
	return out


static func sphere_box(p: Vector3, r: float, b: AABB) -> bool:
	return p.distance_squared_to(p.clamp(b.position, b.end)) < r * r


func sphere_hits(p: Vector3, r: float) -> bool:
	for b in boxes:
		if sphere_box(p, r, b):
			return true
	return false


## Returns {t, point, normal} of the first wall hit, or {} when the way is clear.
func raycast(from: Vector3, dir: Vector3, max_d: float) -> Dictionary:
	var best := max_d
	var normal := Vector3.ZERO
	for b in boxes:
		var tmin := 0.0
		var tmax := best
		var axis := -1
		var miss := false
		for a in 3:
			if absf(dir[a]) < 0.000001:
				if from[a] < b.position[a] or from[a] > b.end[a]:
					miss = true
					break
				continue
			var t1 := (b.position[a] - from[a]) / dir[a]
			var t2 := (b.end[a] - from[a]) / dir[a]
			var lo := minf(t1, t2)
			var hi := maxf(t1, t2)
			if lo > tmin:
				tmin = lo
				axis = a
			tmax = minf(tmax, hi)
			if tmin > tmax:
				miss = true
				break
		if miss or axis < 0:
			continue
		best = tmin
		normal = Vector3.ZERO
		normal[axis] = -signf(dir[axis])
	if normal == Vector3.ZERO:
		return {}
	return {"t": best, "point": from + dir * best, "normal": normal}
