class_name Models
extends RefCounted
## Loads the meshes made in Blender (tools/make_models.py) and slices them for dismemberment.

const FILES := ["weapons_guns", "weapons_heavy", "weapons_melee", "gibs"]

static var data := {}
static var cache := {}
static var extra := {}   # seams and finger bones of the anatomy model


static func ensure() -> void:
	if not data.is_empty():
		return
	for f in FILES:
		var txt := FileAccess.get_file_as_string("res://models/%s.json" % f)
		if txt.is_empty():
			push_error("no model file: " + f)
			continue
		var d: Dictionary = JSON.parse_string(txt)
		for key in d:
			var e: Dictionary = d[key]
			data[key] = _unpack(Marshalls.base64_to_raw(e["p"]), Marshalls.base64_to_raw(e["n"]),
				Marshalls.base64_to_raw(e["c"]), Marshalls.base64_to_raw(e["i"]))
	_load_anatomy()


## The people, their organs and the player's arms: one compressed blob split into text files.
static func _load_anatomy() -> void:
	var text := ""
	var k := 0
	while FileAccess.file_exists("res://models/anat_%02d.dat" % k):
		text += FileAccess.get_file_as_string("res://models/anat_%02d.dat" % k)
		k += 1
	if k == 0:
		push_error("no anatomy files")
		return
	var blob := Marshalls.base64_to_raw(text).decompress_dynamic(-1, FileAccess.COMPRESSION_DEFLATE)
	var head_len := blob.decode_u32(0)
	var head: Dictionary = JSON.parse_string(blob.slice(4, 4 + head_len).get_string_from_utf8())
	var base := 4 + head_len
	for key in head:
		if key == "_extra":
			extra = head[key]
			continue
		var raw: Array[PackedByteArray] = []
		for span in head[key]:
			var from := base + int(span[0])
			raw.append(blob.slice(from, from + int(span[1])))
		data[key] = _unpack(_undelta(raw[0], 3), raw[1], raw[2], _undelta(raw[3], 1))


## The anatomy blob stores 16-bit values as differences from the one `stride` places earlier.
static func _undelta(b: PackedByteArray, stride: int) -> PackedByteArray:
	for k in range(stride * 2, b.size(), 2):
		b.encode_u16(k, (b.decode_u16(k) + b.decode_u16(k - stride * 2)) & 0xFFFF)
	return b


static func has(key: String) -> bool:
	ensure()
	return data.has(key)


static func _unpack(pb: PackedByteArray, nb: PackedByteArray, cb: PackedByteArray, ib: PackedByteArray) -> Dictionary:
	@warning_ignore("integer_division")
	var count: int = pb.size() / 6
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	v.resize(count)
	n.resize(count)
	c.resize(count)
	for k in count:
		v[k] = Vector3(pb.decode_s16(k * 6), pb.decode_s16(k * 6 + 2), pb.decode_s16(k * 6 + 4)) * 0.0001
		n[k] = Vector3(nb.decode_s8(k * 3), nb.decode_s8(k * 3 + 1), nb.decode_s8(k * 3 + 2)).normalized()
		c[k] = Color8(cb[k * 4], cb[k * 4 + 1], cb[k * 4 + 2], cb[k * 4 + 3])
	var idx := PackedInt32Array()
	@warning_ignore("integer_division")
	idx.resize(ib.size() / 2)
	for k in idx.size():
		idx[k] = ib.decode_u16(k * 2)
	return {"v": v, "n": n, "c": c, "i": idx}


static func build(a: Dictionary) -> ArrayMesh:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = a["v"]
	arr[Mesh.ARRAY_NORMAL] = a["n"]
	arr[Mesh.ARRAY_COLOR] = a["c"]
	arr[Mesh.ARRAY_INDEX] = a["i"]
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


static func arrays(key: String) -> Dictionary:
	ensure()
	return data[key]


static func mesh(key: String) -> ArrayMesh:
	ensure()
	if not cache.has(key):
		cache[key] = build(data[key])
	return cache[key]


## Left/right mirrored copy of a mesh arrays dictionary.
static func mirror(a: Dictionary) -> Dictionary:
	var v: PackedVector3Array = a["v"].duplicate()
	var n: PackedVector3Array = a["n"].duplicate()
	for k in v.size():
		v[k].x = -v[k].x
		n[k].x = -n[k].x
	var idx: PackedInt32Array = a["i"].duplicate()
	for t in range(0, idx.size(), 3):
		var tmp := idx[t + 1]
		idx[t + 1] = idx[t + 2]
		idx[t + 2] = tmp
	return {"v": v, "n": n, "c": a["c"], "i": idx}


## Appends mesh b, moved by xf, to the arrays in out.
static func append(out: Dictionary, b: Dictionary, xf: Transform3D) -> void:
	var v: PackedVector3Array = out.get("v", PackedVector3Array())
	var n: PackedVector3Array = out.get("n", PackedVector3Array())
	var c: PackedColorArray = out.get("c", PackedColorArray())
	var idx: PackedInt32Array = out.get("i", PackedInt32Array())
	var base := v.size()
	var bv: PackedVector3Array = b["v"]
	var bn: PackedVector3Array = b["n"]
	var nb := xf.basis.orthonormalized()
	for k in bv.size():
		v.append(xf * bv[k])
		n.append(nb * bn[k])
	c.append_array(b["c"])
	for k in b["i"]:
		idx.append(base + k)
	out["v"] = v
	out["n"] = n
	out["c"] = c
	out["i"] = idx


## Slices a mesh with the horizontal plane y = h. Returns {arr, center, radius} or {} when nothing is left.
static func cut(a: Dictionary, h: float, keep_above: bool, inside := false) -> Dictionary:
	var v: PackedVector3Array = a["v"]
	var nv := v.duplicate()
	var nc: PackedColorArray = a["c"].duplicate()
	var wrong := PackedByteArray()
	wrong.resize(v.size())
	for k in v.size():
		var p := v[k]
		var bad := p.y < h if keep_above else p.y > h
		if bad:
			wrong[k] = 1
			var jag := (fposmod(p.x * 431.0 + p.z * 977.0, 1.0) - 0.5) * 0.034
			if inside:
				nv[k] = Vector3(p.x, h + jag * 0.3, p.z)
				nc[k] = nc[k].darkened(0.2)
			else:
				nv[k] = Vector3(p.x * 0.95, h + jag, p.z * 0.95)
				nc[k] = Color(0.42, 0.03, 0.02, 1.0)
	var idx: PackedInt32Array = a["i"]
	var ni := PackedInt32Array()
	var edge := {}
	for t in range(0, idx.size(), 3):
		var i0 := idx[t]
		var i1 := idx[t + 1]
		var i2 := idx[t + 2]
		var bad := wrong[i0] + wrong[i1] + wrong[i2]
		if bad == 3:
			continue
		ni.append(i0)
		ni.append(i1)
		ni.append(i2)
		if bad > 0:
			for k in [i0, i1, i2]:
				if wrong[k] == 1:
					edge[k] = true
	if ni.is_empty():
		return {}
	var center := Vector2.ZERO
	for k in edge:
		center += Vector2(nv[k].x, nv[k].z)
	center /= maxf(1.0, edge.size())
	var radius := 0.0
	var spread := Vector2.ZERO
	for k in edge:
		radius += Vector2(nv[k].x, nv[k].z).distance_to(center)
		spread += (Vector2(nv[k].x, nv[k].z) - center).abs()
	radius /= maxf(1.0, edge.size())
	# half widths of an ellipse whose outline these points are
	var radii := (spread / maxf(1.0, edge.size()) * (PI / 2.0)).max(Vector2(0.02, 0.02))
	return {"arr": {"v": nv, "n": a["n"], "c": nc, "i": ni}, "center": center, "radius": maxf(radius, 0.02), "radii": radii}


## A ragged bloody cross-section (facing +Y) with a bone in the middle.
static func stump(rx: float, rz: float, bone := true, seed_value := 0, hollow := false) -> ArrayMesh:
	var key := "stump_%d_%d_%d_%d_%d" % [int(rx * 1000), int(rz * 1000), int(bone), seed_value % 4, int(hollow)]
	if cache.has(key):
		return cache[key]
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var idx := PackedInt32Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(key)
	var seg := 14
	var rings := [
		[1.06, -0.006, Color(0.30, 0.02, 0.02)],
		[0.86, 0.012, Color(0.62, 0.05, 0.04)],
		[0.5, 0.004, Color(0.45, 0.02, 0.02)],
		[0.3, 0.016, Color(0.72, 0.16, 0.12)],
	]
	if hollow:
		rings = [
			[1.04, -0.004, Color(0.80, 0.60, 0.36)],
			[0.93, 0.010, Color(0.60, 0.06, 0.05)],
			[0.78, 0.004, Color(0.34, 0.02, 0.02)],
		]
	for r in rings.size():
		for s in seg:
			var ang := TAU * s / seg
			var jit := rng.randf_range(0.86, 1.14)
			var rad: float = rings[r][0]
			var y: float = rings[r][1]
			var col: Color = rings[r][2]
			v.append(Vector3(cos(ang) * rx * rad * jit, y + rng.randf_range(-0.006, 0.008), sin(ang) * rz * rad * jit))
			n.append(Vector3.UP)
			c.append(col)
	v.append(Vector3(0, 0.008, 0))
	n.append(Vector3.UP)
	c.append(Color(0.5, 0.03, 0.03))
	for r in rings.size() - 1:
		for s in seg:
			var a0 := r * seg + s
			var a1 := r * seg + (s + 1) % seg
			var b0 := a0 + seg
			var b1 := a1 + seg
			idx.append_array(PackedInt32Array([a0, a1, b0, a1, b1, b0]))
	var centre := v.size() - 1
	for s in seg:
		if not hollow:
			idx.append_array(PackedInt32Array([(rings.size() - 1) * seg + s, (rings.size() - 1) * seg + (s + 1) % seg, centre]))
	if bone and not hollow:
		var br := minf(rx, rz) * 0.24
		var base := v.size()
		var bs := 8
		for ring in 2:
			for s in bs:
				var ang := TAU * s / bs
				var top := 0.004 if ring == 0 else 0.03 + rng.randf_range(-0.012, 0.014)
				v.append(Vector3(cos(ang) * br, top, sin(ang) * br))
				n.append(Vector3(cos(ang), 0.3, sin(ang)).normalized())
				c.append(Color(0.9, 0.86, 0.74))
		v.append(Vector3(0, 0.022, 0))
		n.append(Vector3.UP)
		c.append(Color(0.55, 0.12, 0.08))
		for s in bs:
			var a0 := base + s
			var a1 := base + (s + 1) % bs
			idx.append_array(PackedInt32Array([a0, a1, a0 + bs, a1, a1 + bs, a0 + bs, a0 + bs, a1 + bs, v.size() - 1]))
	var m := build({"v": v, "n": n, "c": c, "i": idx})
	cache[key] = m
	return m


## A basis whose Y axis is the given direction.
static func up_basis(y: Vector3) -> Basis:
	var x := y.cross(Vector3.FORWARD)
	if x.length_squared() < 0.01:
		x = y.cross(Vector3.RIGHT)
	x = x.normalized()
	return Basis(x, y, x.cross(y))
