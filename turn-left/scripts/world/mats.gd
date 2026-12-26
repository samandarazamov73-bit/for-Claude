class_name Mats
extends RefCounted
## Все материалы игры в одном месте. Кэшируются: один материал — один вызов отрисовки на всю сцену.

static var _c: Dictionary = {}

## На Mac обходимся без анизотропной фильтрации: видеокарты без argument buffers держат не больше 16 сэмплеров
## на шейдер, с ней земля и стены не собираются. Ключ --plain включает то же самое для проверки на ПК.
static var plain := OS.has_feature("macos") or "--plain" in OS.get_cmdline_user_args()

const T := "res://assets/textures/%s/%s_%s.jpg"


static func tex(path: String) -> Texture2D:
	if not _c.has(path):
		_c[path] = load(path)
	return _c[path]


## Модель остаётся в памяти: второй раз с диска не читается и не догружается посреди сцены.
static func scene(path: String) -> PackedScene:
	if not _c.has(path):
		_c[path] = load(path)
	return _c[path]


static func map(n: String, kind: String) -> Texture2D:
	return tex(T % [n, n, kind])


## PBR из assets/textures. wet 0..1 темнит и делает глаже; uv — масштаб.
static func pbr(n: String, uv := 1.0, tint := Color.WHITE, wet := 0.0, two_sided := false) -> StandardMaterial3D:
	var k := "pbr_%s_%s_%s_%s_%s" % [n, uv, tint.to_html(), wet, two_sided]
	if _c.has(k):
		return _c[k]
	var m := StandardMaterial3D.new()
	m.albedo_texture = map(n, "diff")
	m.albedo_color = tint.darkened(wet * 0.35)
	m.normal_enabled = true
	m.normal_texture = map(n, "nor")
	m.normal_scale = 1.1
	m.orm_texture = null
	m.roughness_texture = map(n, "arm")
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.roughness = 1.0 - wet * 0.55
	m.ao_enabled = true
	m.ao_texture = map(n, "arm")
	m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.metallic_texture = map(n, "arm")
	m.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	m.metallic = 1.0 if n.contains("rust") or n.contains("iron") else 0.0
	m.uv1_scale = Vector3(uv, uv, uv)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS if plain else BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if two_sided:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_c[k] = m
	return m


static func flat(c: Color, rough := 0.7, metal := 0.0, emit := 0.0) -> StandardMaterial3D:
	var k := "flat_%s_%s_%s_%s" % [c.to_html(), rough, metal, emit]
	if _c.has(k):
		return _c[k]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emit
	_c[k] = m
	return m


static func shader(file: String, params: Dictionary, key := "") -> ShaderMaterial:
	if key != "" and _c.has(key):
		return _c[key]
	var m := ShaderMaterial.new()
	m.shader = tex_shader(file)
	for p: String in params:
		m.set_shader_parameter(p, params[p])
	if key != "":
		_c[key] = m
	return m


static func tex_shader(file: String) -> Shader:
	var p := "res://shaders/%s.gdshader" % file
	if not _c.has(p):
		var s: Shader = load(p)
		if plain and s.code.contains("_anisotropic"):
			var q := Shader.new()
			q.code = s.code.replace("_anisotropic", "")
			s = q
		_c[p] = s
	return _c[p]


static func noise() -> Texture2D:
	return tex("res://assets/decals/noise.png")


static func blood(mask: String, fresh := 0.6, strength := 1.0) -> ShaderMaterial:
	return shader("wet_surface", {"mask": tex("res://assets/decals/%s.png" % mask), "fresh": fresh, "strength": strength}, "blood_%s_%s_%s" % [mask, fresh, strength])


## Земля леса. track — рисовать ли колею.
static func ground(track := true, wet := 0.7) -> ShaderMaterial:
	return shader("ground", {
		"a_alb": map("forest_ground_04", "diff"), "a_nor": map("forest_ground_04", "nor"),
		"b_alb": map("leaves_forest_ground", "diff"), "b_nor": map("leaves_forest_ground", "nor"),
		"c_alb": map("brown_mud_leaves_01", "diff"), "c_nor": map("brown_mud_leaves_01", "nor"), "c_arm": map("brown_mud_leaves_01", "arm"),
		"noise_tex": noise(), "track_on": 1.0 if track else 0.0, "wet": wet}, "ground_%s_%s" % [track, wet])


## Первый узел-меш из glTF (или по имени). Меши кэшируются — экземпляры делят память.
static func mesh(path: String, node := "") -> Mesh:
	var k := path + "#" + node
	if _c.has(k):
		return _c[k]
	var s: Node = scene(path).instantiate()
	var out: Mesh = null
	for m: MeshInstance3D in s.find_children("*", "MeshInstance3D", true, false):
		var kk := path + "#" + String(m.name)
		if not _c.has(kk):
			_c[kk] = m.mesh
		if out == null and (node == "" or String(m.name) == node):
			out = m.mesh
	s.free()
	if out == null:
		push_error("Нет меша %s в %s" % [node, path])
		out = BoxMesh.new()
	_c[k] = out
	return out


static func prop_mesh(n: String, sub := "") -> Mesh:
	return mesh("res://assets/props/%s/%s.gltf" % [n, n], sub)


static func clear() -> void:
	_c.clear()
