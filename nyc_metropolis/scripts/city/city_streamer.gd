class_name CityStreamer
extends Node3D
## District chunks (256 m). A light version of every chunk is resident; full detail is loaded on worker threads around
## the camera and released when it moves away. Props are instanced per chunk with their own visibility ranges.

const CHUNK := 256.0
const DETAIL: Array[String] = ["ground", "marks", "bld0"]
## kind -> [model, far range, near range, casts shadow, material, tier(0 = always built, 1 = only with detail)]
const PROPS := {
	"tank": ["tank", 2300.0, 0.0, true, "prop", 0], "ac": ["ac", 1500.0, 0.0, false, "prop", 0], "duct": ["duct", 1500.0, 0.0, false, "prop", 0], "antenna": ["antenna", 2600.0, 0.0, false, "prop", 0], "crane": ["crane", 5000.0, 0.0, false, "prop", 0], "billboard": ["billboard", 2200.0, 0.0, false, "prop", 0],
	"vent": ["vent", 620.0, 0.0, false, "prop", 1], "lamp": ["lamp", 620.0, 0.0, true, "prop", 1], "signal": ["signal", 620.0, 0.0, true, "prop", 1], "hydrant": ["hydrant", 330.0, 0.0, false, "prop", 1], "bench": ["bench", 380.0, 0.0, true, "prop", 1], "bin": ["bin", 330.0, 0.0, false, "prop", 1], "mailbox": ["mailbox", 330.0, 0.0, false, "prop", 1],
	"bikerack": ["bikerack", 330.0, 0.0, false, "prop", 1], "fountain": ["fountain", 300.0, 0.0, false, "prop", 1], "busstop": ["busstop", 600.0, 0.0, true, "prop", 1], "subway": ["subway", 600.0, 0.0, true, "prop", 1], "fire_escape": ["fire_escape", 430.0, 0.0, false, "prop", 1],
	"excavator": ["excavator", 900.0, 0.0, true, "prop", 1], "barrier": ["barrier", 600.0, 0.0, false, "prop", 1], "materials": ["materials", 700.0, 0.0, true, "prop", 1], "scaffold": ["scaffold", 700.0, 0.0, true, "prop", 1], "vendor": ["vendor", 600.0, 0.0, true, "prop", 1], "flag": ["flag", 700.0, 0.0, true, "prop", 1], "mixer_p": ["mixer", 800.0, 0.0, true, "prop", 1], "dump_p": ["dump", 800.0, 0.0, true, "prop", 1],
	"bush": ["bush", 300.0, 0.0, false, "tree", 1],
	"worker": ["worker", 420.0, 0.0, true, "person", 1], "sitter": ["sitter", 360.0, 0.0, false, "person", 1], "stander": ["ped", 420.0, 0.0, true, "person", 1], "parked": ["", 900.0, 0.0, true, "prop", 1]}

class Chunk:
	var key: Vector2i; var centre: Vector3; var lite: Array[MeshInstance3D] = []; var full: Node3D; var want := false; var pending: Array[String] = []; var tier1: Node3D; var occ: OccluderInstance3D; var parked: Array = []

var world: World
var chunks: Dictionary = {}
var far_tiles: Array[MeshInstance3D] = []
var loaded := 0
var lod0_range := 750.0
var _queue: Array[Chunk] = []
var _clock := 0.0
var _models: Dictionary = {}
var _trees: Array[GeometryInstance3D] = []
var _scaled: Array[GeometryInstance3D] = []
var _prop_scale := 1.0
var hero := 40.0                              ## parked cars closer than this are drawn in full detail
var _near: Dictionary = {}                    ## model -> MultiMesh

func setup(w: World) -> void:
	world = w; var idx: Dictionary = world.data.index.city
	for n: String in idx:
		var k := n.split("_"); var kind := k[0]
		if kind in ["lm", "lmd"] or n == "farland" or kind == "far":
			var mi := _mesh_node(n, world.mats.ground if n == "farland" else world.mats.building); add_child(mi)
			if kind == "lmd": mi.visibility_range_end = 4200.0
			if kind == "far": far_tiles.append(mi)
			continue
		var c := _chunk(Vector2i(int(k[1]), int(k[2])))
		if kind in ["groundf", "bld1"]:
			var mi := _mesh_node(n, world.mats.ground if kind == "groundf" else world.mats.building); add_child(mi); c.lite.append(mi)
	for c: Chunk in chunks.values():
		if idx.has("elev_%d_%d" % [c.key.x, c.key.y]): var mi := _mesh_node("elev_%d_%d" % [c.key.x, c.key.y], world.mats.building); add_child(mi)       # viaducts have no reduced version
		if idx.has("occ_%d_%d" % [c.key.x, c.key.y]):
			c.occ = OccluderInstance3D.new(); c.occ.occluder = load("res://assets/city/occ_%d_%d.res" % [c.key.x, c.key.y]); c.occ.position = c.centre; add_child(c.occ)
		_props(c, 0, self)
	_trees_build()

func _chunk(k: Vector2i) -> Chunk:
	if not chunks.has(k): var c := Chunk.new(); c.key = k; c.centre = Vector3((k.x + 0.5) * CHUNK, 0, (k.y + 0.5) * CHUNK); chunks[k] = c
	return chunks[k]

func _mesh_node(n: String, mat: Material, mesh: Mesh = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); mi.mesh = mesh if mesh else load("res://assets/city/%s.res" % n); mi.material_override = mat
	var o: Vector3 = world.data.index.city[n].o; mi.position = o; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mi.name = n; return mi

func model(n: String) -> Mesh:
	if not _models.has(n): _models[n] = load("res://assets/models/%s.res" % n)
	return _models[n]

func apply(q: Dictionary) -> void:
	hero = q.hero
	for n in ["sedan", "taxi", "suv", "van", "truck"]: world.mats.hero(n).set_shader_parameter("near_cut", hero)
	lod0_range = q.lod0; var s: float = q.props; _prop_scale = s
	for t in _trees:
		if is_instance_valid(t): (t as MultiMeshInstance3D).multimesh.visible_instance_count = int((t as MultiMeshInstance3D).multimesh.instance_count * q.trees)
	var keep: Array[GeometryInstance3D] = []
	for i in _scaled.size():
		if is_instance_valid(_scaled[i]): keep.append(_scaled[i]); _scaled[i].visibility_range_end = float(_scaled[i].get_meta("r")) * s      # entries of unloaded chunks are dropped here
	_scaled = keep

func _process(dt: float) -> void:
	_clock -= dt
	if _clock <= 0.0: _clock = 0.25; _plan()
	_near_parked()
	_pump()

## The instanced chunk copy of a parked car hides itself within the same radius (near_cut in vehicle.gdshader).
func _near_parked() -> void:
	var eye := world.camera.global_position; var b := {}
	for n in ["sedan", "taxi", "suv", "van", "truck"]:
		b[n] = PackedFloat32Array()
		if not _near.has(n):
			var mm := CityMaterials.instances(model(n + "_h0"), 64); mm.custom_aabb = AABB(Vector3(-5000, -50, -5000), Vector3(10000, 400, 10000)); var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.material_override = world.mats.hero(n); mi.ignore_occlusion_culling = true; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(mi); _near[n] = mm
	if eye.y < hero + 4.0:
		for c: Chunk in chunks.values():
			if c.full == null or maxf(absf(eye.x - c.centre.x), absf(eye.z - c.centre.z)) > 128.0 + hero + 20.0: continue
			for q: Array in c.parked:
				var p: Vector4 = q[1]
				if Vector3(p.x, p.y, p.z).distance_to(eye) >= hero: continue
				var co := cos(p.w); var si := sin(p.w); b[q[0]] += PackedFloat32Array([co, 0.0, si, p.x, 0.0, 1.0, 0.0, p.y, -si, 0.0, co, p.z, 1.0, 1.0, 1.0, 1.0, q[2], 0.0, -1.0, 0.0])
	for n: String in b:
		var mm: MultiMesh = _near[n]; var f: PackedFloat32Array = b[n]; var k := mini(f.size() / 20, 64); mm.visible_instance_count = k
		if k: f.resize(64 * 20); mm.buffer = f

func _plan() -> void:
	var p := world.camera.global_position; var near: Array[Chunk] = []
	for c: Chunk in chunks.values():
		var d := Vector3(maxf(0.0, absf(p.x - c.centre.x) - 128.0), maxf(0.0, p.y - 60.0), maxf(0.0, absf(p.z - c.centre.z) - 128.0)).length()
		c.set_meta("d", d)
		if d < lod0_range: c.want = true
		elif d > lod0_range * 1.18: c.want = false                 # hysteresis: no flicker at the border
		if c.want and c.full == null and c.pending.is_empty() and not _queue.has(c): near.append(c)
		elif not c.want and c.full != null: _unload(c)
	near.sort_custom(func(a: Chunk, b: Chunk) -> bool: return a.get_meta("d") < b.get_meta("d"))
	_queue.append_array(near)

func _pump() -> void:
	# at most two chunks in flight; one finished chunk is attached per frame
	var flight := 0
	for c in _queue.duplicate():
		if not c.want and c.pending.is_empty(): _queue.erase(c); continue
		if c.pending.is_empty():
			if flight >= 2: break
			for k in DETAIL:
				var n := "%s_%d_%d" % [k, c.key.x, c.key.y]
				if world.data.index.city.has(n): c.pending.append(n); ResourceLoader.load_threaded_request("res://assets/city/%s.res" % n)
			flight += 1
			if c.pending.is_empty(): _queue.erase(c)
			continue
		flight += 1
		if c.pending.all(func(n: String) -> bool: return ResourceLoader.load_threaded_get_status("res://assets/city/%s.res" % n) == ResourceLoader.THREAD_LOAD_LOADED):
			_attach(c); _queue.erase(c); return

func _attach(c: Chunk) -> void:
	c.full = Node3D.new(); c.full.name = "chunk_%d_%d" % [c.key.x, c.key.y]
	for n in c.pending:
		var mi := _mesh_node(n, world.mats.building if n.begins_with("bld") else world.mats.ground, ResourceLoader.load_threaded_get("res://assets/city/%s.res" % n))
		if n.begins_with("marks"): mi.visibility_range_end = 900.0
		c.full.add_child(mi)
	c.pending.clear(); _props(c, 1, c.full); add_child(c.full); loaded += 1
	for m in c.lite: m.visible = false

func _unload(c: Chunk) -> void:
	c.full.queue_free(); c.full = null; loaded -= 1
	for m in c.lite: m.visible = true

func is_idle() -> bool: return _queue.is_empty()

# ---- instanced props -------------------------------------------------------------------
func _multimesh(mesh: Mesh, xf: Array[Transform3D], cu: PackedColorArray, mat: Material, rng: float, shadow: bool, parent: Node) -> MultiMeshInstance3D:
	var mm := CityMaterials.instances(mesh, xf.size())
	for i in xf.size(): mm.set_instance_transform(i, xf[i]); mm.set_instance_custom_data(i, cu[i])
	var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.material_override = mat; mi.set_meta("r", rng); mi.visibility_range_end = rng * _prop_scale
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi); _scaled.append(mi); return mi

func _props(c: Chunk, tier: int, parent: Node) -> void:
	for kind: String in PROPS:
		var s: Array = PROPS[kind]
		if s[5] != tier: continue
		if kind == "parked": _parked(c, parent); continue
		if not world.data.props.has(kind) or not world.data.props[kind].has(c.key): continue
		var a: PackedFloat32Array = world.data.props[kind][c.key]; var sets := {}
		for i in range(0, a.size(), 7):
			var h := hash(Vector2(a[i], a[i + 2])); var yaw := a[i + 3]; var sc := a[i + 4]; var cu := Color(h % 24, (h >> 5) % 24, float(h % 97) / 97.0, 0); var mdl: String = s[0]
			if kind == "signal": yaw = PI * 0.5 - yaw; sc = 1.0; cu = Color(world.net.signals[int(a[i + 5])], a[i + 6], 0, 0)
			elif s[4] == "person": cu = Color(0, 0, h % 1024, 0)
			if kind == "stander": mdl = PedestrianManager.PEOPLE[h % 4] + "_h1"
			if not sets.has(mdl): sets[mdl] = [[] as Array[Transform3D], PackedColorArray()]
			if kind == "fire_escape":
				for f in range(1, int(a[i + 5])): sets[mdl][0].append(Transform3D(Basis(Vector3.UP, yaw).scaled_local(Vector3(1, sc / 3.3, 1)), Vector3(a[i], a[i + 1] + sc * f, a[i + 2]))); sets[mdl][1].append(cu)
			else: sets[mdl][0].append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc), Vector3(a[i], a[i + 1], a[i + 2]))); sets[mdl][1].append(cu)
		for m: String in sets: _multimesh(model(m), sets[m][0], sets[m][1], world.mats.hero(m.get_slice("_", 0)) if m.ends_with("_h1") else world.mats.person if s[4] == "person" else (world.mats.tree if s[4] == "tree" else world.mats.prop), s[1], s[3], parent)

func _parked(c: Chunk, parent: Node) -> void:
	var spots := world.net.parking_in(c.key); var sets := {}; c.parked.clear()
	for p: Vector4 in spots:
		var h := hash(p); var r := h % 100; var m := "sedan_l" if r < 40 else ("suv_l" if r < 78 else ("van_l" if r < 90 else ("taxi_l" if r < 93 else "truck")))
		for lod in 2:
			m = m.get_slice("_", 0); var base := m; m += "_h1" if lod == 0 else ("_l" if m != "truck" else "")
			var key := "%d%s" % [lod, m]
			if not sets.has(key): sets[key] = [[] as Array[Transform3D], PackedColorArray()]
			sets[key][0].append(Transform3D(Basis(Vector3.UP, p.w), Vector3(p.x, p.y, p.z))); sets[key][1].append(Color(0 if m.begins_with("taxi") else 1 + (h >> 7) % 11, 1 + (h >> 11) % 11, -1 if lod == 0 else 0, 1 if lod == 0 else 0))
			if lod == 0: c.parked.append([base, p, float(0 if base == "taxi" else 1 + (h >> 7) % 11)])
	for k: String in sets:
		var mi := _multimesh(model(k.substr(1)), sets[k][0], sets[k][1], world.mats.hero(k.substr(1).get_slice("_", 0)) if k[0] == "0" else world.mats.prop, 210.0 if k[0] == "0" else 1100.0, false, parent)
		if k[0] == "1":
			mi.visibility_range_begin = 210.0 * _prop_scale
			var sh := _multimesh(mi.multimesh.mesh, sets[k][0], sets[k][1], world.mats.prop, 330.0, true, parent); sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY

func _trees_build() -> void:
	var d: Dictionary = world.data.props["tree"]; var lod := [[0.0, 190.0], [190.0, 430.0], [430.0, 6000.0]]
	for key: Vector2i in d:
		var a: PackedFloat32Array = d[key]
		for sp in 2:
			var xf: Array[Transform3D] = []; var cu := PackedColorArray()
			for i in range(0, a.size(), 7):
				if (i / 7) % 2 != sp: continue
				xf.append(Transform3D(Basis(Vector3.UP, a[i + 3]).scaled(Vector3(a[i + 4], a[i + 4] * (0.9 + 0.2 * fmod(a[i + 3] * 7.0, 1.0)), a[i + 4])), Vector3(a[i], a[i + 1], a[i + 2]))); cu.append(Color(0, 0, 0, 0))
			if xf.is_empty(): continue
			for l in 3:
				var mi := _multimesh(model("tree%s%d" % ["" if sp == 0 else "b", l]), xf, cu, world.mats.tree, lod[l][1], l < 2, self); mi.visibility_range_begin = lod[l][0]; mi.visibility_range_end = lod[l][1]; _scaled.erase(mi); _trees.append(mi)
