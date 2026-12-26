class_name Mats
extends RefCounted
## Shared materials.

const BODY_SHADER := """
shader_type spatial;
render_mode diffuse_lambert, specular_disabled, cull_disabled;
uniform vec4 skin : source_color = vec4(0.85, 0.63, 0.50, 1.0);
uniform vec4 shirt : source_color = vec4(0.3, 0.4, 0.6, 1.0);
uniform vec4 pants : source_color = vec4(0.2, 0.2, 0.25, 1.0);
uniform vec4 wounds[8];
uniform int wound_count = 0;
uniform vec4 holes[4];
uniform int hole_count = 0;
varying vec3 lp;

void vertex() {
	lp = VERTEX;
}

vec3 lin(vec3 c) {
	return mix(pow((c + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), c * (1.0 / 12.92), vec3(lessThan(c, vec3(0.04045))));
}

void fragment() {
	vec3 base = COLOR.rgb;
	if (!OUTPUT_IS_SRGB) {
		base = lin(base);
	}
	float a = COLOR.a;
	if (a < 0.35) {
		base *= pants.rgb;
	} else if (a < 0.62) {
		base *= shirt.rgb;
	} else if (a < 0.87) {
		base *= skin.rgb;
	}
	float blood = 0.0;
	float hole = 0.0;
	float rim = 0.0;
	// torn open: the skin is gone here and the organs inside show
	if (hole_count > 0) {
		// a torn, uneven edge rather than a speckled one
		float m = 0.011 * sin(lp.x * 157.0 + lp.z * 61.0) * sin(lp.y * 139.0) + 0.008 * sin(lp.x * 71.0 - lp.y * 97.0 + lp.z * 113.0);
		for (int i = 0; i < hole_count; i++) {
			float l = length(lp - holes[i].xyz) + m;
			if (l < holes[i].w) {
				discard;
			}
			if (l < holes[i].w + 0.024) {
				blood = 1.0;
				rim = max(rim, step(l, holes[i].w + 0.01));
			}
		}
	}
	if (wound_count > 0) {
		float n = fract(sin(dot(floor(lp * 95.0), vec3(12.9898, 78.233, 37.719))) * 43758.5453);
		for (int i = 0; i < wound_count; i++) {
			vec3 d = lp - wounds[i].xyz;
			if (d.y < 0.0) {
				d.y *= 0.42;
			}
			float l = length(d);
			if (l + n * 0.022 < wounds[i].w) {
				blood = 1.0;
			}
			if (l < wounds[i].w * 0.2) {
				hole = 1.0;
			}
		}
	}
	vec3 bc = vec3(0.36, 0.015, 0.012);
	if (!OUTPUT_IS_SRGB) {
		bc = lin(bc);
	}
	if (!FRONT_FACING) {
		base = bc * 0.6;
		NORMAL = -NORMAL;
	}
	base = mix(base, bc, blood * 0.92);
	vec3 fat = vec3(0.82, 0.55, 0.3);
	if (!OUTPUT_IS_SRGB) {
		fat = lin(fat);
	}
	base = mix(base, fat, rim * 0.7);
	ALBEDO = mix(base, bc * 0.25, hole);
	ROUGHNESS = 1.0;
}
"""

static var _body: Shader
static var _wet: StandardMaterial3D = null
static var _solid: StandardMaterial3D
static var _flat := {}


static func body(skin: Color, shirt: Color, pants: Color) -> ShaderMaterial:
	if _body == null:
		_body = Shader.new()
		_body.code = BODY_SHADER
	var m := ShaderMaterial.new()
	m.shader = _body
	m.set_shader_parameter("skin", skin)
	m.set_shader_parameter("shirt", shirt)
	m.set_shader_parameter("pants", pants)
	return m


static func set_holes(m: ShaderMaterial, holes: Array) -> void:
	var arr := PackedVector4Array()
	for h in holes:
		arr.append(h)
	var used := arr.size()
	arr.resize(4)
	m.set_shader_parameter("holes", arr)
	m.set_shader_parameter("hole_count", used)


static func set_wounds(m: ShaderMaterial, wounds: Array) -> void:
	var arr := PackedVector4Array()
	for w in wounds:
		arr.append(w)
	var used := arr.size()
	arr.resize(8)
	m.set_shader_parameter("wounds", arr)
	m.set_shader_parameter("wound_count", used)


## Lit material using vertex colours (weapons, organs, chunks, stumps).
static func solid() -> StandardMaterial3D:
	if _solid == null:
		_solid = StandardMaterial3D.new()
		_solid.vertex_color_use_as_albedo = true
		_solid.vertex_color_is_srgb = true
		_solid.roughness = 0.55
		_solid.metallic = 0.15
		_solid.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _solid


## Organs and bone: the same vertex colours with a wet sheen.
static func wet() -> StandardMaterial3D:
	if _wet == null:
		_wet = StandardMaterial3D.new()
		_wet.vertex_color_use_as_albedo = true
		_wet.vertex_color_is_srgb = true
		_wet.roughness = 0.27
		_wet.metallic = 0.08
		_wet.metallic_specular = 0.65
		_wet.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _wet


static func flat(col: Color) -> StandardMaterial3D:
	var key := col.to_html()
	if not _flat.has(key):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = col
		if col.a < 1.0:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_flat[key] = m
	return _flat[key]


## Unshaded, drawn over the world (menus).
static func overlay(col: Color, priority: int) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.no_depth_test = true
	m.render_priority = priority
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func box(size: Vector3, material: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = material
	return mi


static func model(key: String, material: Material = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = Models.mesh(key)
	mi.material_override = material if material != null else solid()
	return mi


static func label(text: String, size := 48, color := Color.WHITE) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.outline_size = 12
	l.modulate = color
	l.pixel_size = 0.001
	return l
