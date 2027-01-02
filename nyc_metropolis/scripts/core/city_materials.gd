class_name CityMaterials
extends RefCounted
## One shared material per surface family; nothing in the city owns a private material.

var building: ShaderMaterial; var ground: ShaderMaterial; var water: ShaderMaterial; var prop: ShaderMaterial
var tree: ShaderMaterial; var person: ShaderMaterial; var blade: ShaderMaterial; var wake: ShaderMaterial; var clouds: ShaderMaterial; var sky: ShaderMaterial

## Instanced mesh with per-instance data. Colours are always on: without them the Compatibility renderer misreads the custom data.
static func instances(mesh: Mesh, count := 0) -> MultiMesh:
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true; mm.use_custom_data = true; mm.mesh = mesh; mm.instance_count = count
	for i in count: mm.set_instance_color(i, Color.WHITE)
	return mm

var heroes: Dictionary = {}; var hero_info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/data/hero.json")); var _data: CityData

func _init(data: CityData) -> void:
	_data = data
	var t := "res://assets/textures/"
	building = _make("building", data, {"shop_signs": load(t + "signs_shop.png"), "wall_albedo": load(t + "walls_albedo.jpg"), "wall_nr": load(t + "walls_nr.jpg"), "pano": load("res://assets/sky/kloppenheim_06_puresky_2k.hdr")})
	ground = _make("ground", data, {"g_albedo": load(t + "ground_albedo.jpg"), "g_nr": load(t + "ground_nr.jpg"), "far_ground": load(t + "ground_far.jpg"), "tree_sun": load("res://assets/data/tree_sun.res")})
	water = _make("water", data, {"wave_n": load(t + "water_n.png")})
	prop = _make("prop", data, {}); person = _make("person", data, {})
	tree = _make("tree", data, {"leaves": load(t + "leaves.png"), "crowns": load(t + "crowns.png"), "tree_sun": load("res://assets/data/tree_sun.res")})
	blade = _make("blade", data, {"names": load(t + "signs_street.png")}); wake = _make("wake", data, {}); clouds = _make("clouds", data, {})
	sky = _make("sky", data, {"pano": load("res://assets/sky/kloppenheim_06_puresky_2k.hdr")})

## Textured material of one detailed vehicle or person.
func hero(n: String) -> ShaderMaterial:
	if heroes.has(n): return heroes[n]
	var i: Dictionary = hero_info[n]; var t := "res://assets/textures/hero/" + ("taxi" if n == "sedan" else n); var p := {"colour_tex": load(t + "_c.jpg"), "mask_tex": load(t + "_m.png")}
	if i.has("walk"): p.merge({"anim_tex": load("res://assets/models/%s_anim.res" % n), "stride": Vector2(i.stride[0], i.stride[1]), "frames": Vector2(i.walk, i.run), "suit": 1.0 if n == "suit" else 0.0})
	else: p["gain"] = i.gain
	heroes[n] = _make("walker" if i.has("walk") else "vehicle", _data, p); return heroes[n]

func _make(n: String, d: CityData, p: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new(); m.shader = load("res://shaders/%s.gdshader" % n)
	m.set_shader_parameter("noise_tex", load("res://assets/textures/noise.png"))
	for s in ["near", "far"]:
		m.set_shader_parameter("sun_" + s, load("res://assets/data/sun_%s.res" % s))
		var r := d.district if s == "near" else d.context
		m.set_shader_parameter(s + "_rect", Vector4(r.position.x, r.position.y, 1.0 / r.size.x, 1.0 / r.size.y))
	for k in p: m.set_shader_parameter(k, p[k])
	return m
