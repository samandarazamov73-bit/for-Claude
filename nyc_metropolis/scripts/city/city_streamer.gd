class_name CityStreamer
extends Node3D
## Three levels. Far away a tile of 6 x 6 chunks is one merged mesh and is always resident. Closer, the tile is replaced by the light
## version of its 256 m chunks, and around the camera these by full detail. Both are loaded on worker threads and released again.

const CHUNK := 256.0
const TILE := 1536.0
const FLIGHTS := 6                             ## chunks being read from disk at the same time
const DETAIL: Array[String] = ["ground", "marks", "bld0"]
## kind -> [model, far range, near range, casts shadow, material, tier(0 = with the light version, 1 = only with detail, 2 = always)]
const PROPS := {
	"tank": ["tank", 2300.0, 0.0, true, "prop", 0], "ac": ["ac", 1500.0, 0.0, false, "prop", 0], "duct": ["duct", 1500.0, 0.0, false, "prop", 0], "antenna": ["antenna", 2600.0, 0.0, false, "prop", 0], "crane": ["crane", 5000.0, 0.0, false, "prop", 2], "billboard": ["billboard", 2200.0, 0.0, false, "prop", 2],
	"vent": ["vent", 620.0, 0.0, false, "prop", 1], "lamp": ["lamp", 620.0, 0.0, true, "prop", 1], "signal": ["signal", 620.0, 0.0, true, "prop", 1], "hydrant": ["hydrant", 330.0, 0.0, false, "prop", 1], "bench": ["bench", 380.0, 0.0, true, "prop", 1], "bin": ["bin", 330.0, 0.0, false, "prop", 1], "mailbox": ["mailbox", 330.0, 0.0, false, "prop", 1],
	"bikerack": ["bikerack", 330.0, 0.0, false, "prop", 1], "fountain": ["fountain", 300.0, 0.0, false, "prop", 1], "busstop": ["busstop", 600.0, 0.0, true, "prop", 1], "subway": ["subway", 600.0, 0.0, true, "prop", 1], "fire_escape": ["fire_escape", 430.0, 0.0, false, "prop", 1],
	"excavator": ["excavator", 900.0, 0.0, true, "prop", 1], "barrier": ["barrier", 600.0, 0.0, false, "prop", 1], "materials": ["materials", 700.0, 0.0, true, "prop", 1], "scaffold": ["scaffold", 700.0, 0.0, true, "prop", 1], "vendor": ["vendor", 600.0, 0.0, true, "prop", 1], "flag": ["flag", 700.0, 0.0, true, "prop", 1], "mixer_p": ["mixer", 800.0, 0.0, true, "prop", 1], "dump_p": ["dump", 800.0, 0.0, true, "prop", 1],
	"blade": ["blade", 130.0, 0.0, false, "blade", 1], "bush": ["bush", 300.0, 0.0, false, "tree", 1],
	"worker": ["worker", 420.0, 0.0, true, "person", 1], "sitter": ["sitter", 360.0, 0.0, false, "person", 1], "stander": ["ped", 420.0, 0.0, true, "person", 1], "parked": ["", 900.0, 0.0, true, "prop", 1]}

class Chunk:
	var key: Vector2i; var centre: Vector3; var tile: Tile; var d := 1.0e9; var want := false                 # want: full detail
	var base: Node3D; var lite: Array[MeshInstance3D] = []; var far_trees: Array[MultiMeshInstance3D] = []; var full: Node3D
	var pending: Array[String] = []; var job := 0; var parked: Array = []                                      # job: 0 none, 1 light version, 2 detail

class Tile:
	var key: Vector2i; var centre: Vector3; var d := 1.0e9; var want := false; var ready := false; var far: Array[Node3D] = []; var chunks: Array[Chunk] = []

var world: World
var chunks: Dictionary = {}
var tiles: Dictionary = {}
var far_tiles: Array[MeshInstance3D] = []
var loaded := 0
var lite_loaded := 0
var lod0_range := 750.0
var lite_range := 1200.0
var _queue: Array[Chunk] = []
var _full: Array[Chunk] = []
var _clock := 0.0
var _models: Dictionary = {}
var _trees: Array[GeometryInstance3D] = []
var _scaled: Array[GeometryInstance3D] = []
var _prop_scale := 1.0
var _tree_share := 1.0
var hero := 40.0                              ## parked cars closer than this are drawn in full detail
var _near: Dictionary = {}                    ## model -> MultiMesh

func setup(w: World) -> void:
	world = w; var idx: Dictionary = world.data.index.city
	for n: String in idx:
		var k := n.split("_"); var kind := k[0]; var on_ground := n == "farland" or kind in ["groundt", "groundc", "edeck"]
		if kind in ["groundf", "bld1", "ground", "marks", "bld0", "occ"]: _chunk(Vector2i(int(k[1]), int(k[2]))); continue
		var mi := _mesh_node(n, world.mats.ground if on_ground else world.mats.building); add_child(mi)            # landmarks, viaducts, skyline and the merged tiles stay
		if kind == "lmd": mi.visibility_range_end = 4200.0
		if kind == "far": far_tiles.append(mi)
		if kind in ["bldt", "groundt"]: _tile(Vector2i(int(k[1]), int(k[2]))).far.append(mi)
	for c: Chunk in chunks.values(): _props(c, 2, self)
	for t: Tile in tiles.values(): _tile_trees(t)
	var ring := {}; var rd: Dictionary = world.data.props.get("tree_far", {})                                   # parks and yards beyond the detailed area
	for k: Vector2i in rd: var q := Vector2i(floori(k.x / 6.0), floori(k.y / 6.0)); if not ring.has(q): ring[q] = PackedFloat32Array()
	for k: Vector2i in rd: ring[Vector2i(floori(k.x / 6.0), floori(k.y / 6.0))] += rd[k]
	for q: Vector2i in ring: for sp in 2: _forest(ring[q], PackedInt32Array(range(ring[q].size() / 7)), sp, [2], self)

func _tile(k: Vector2i) -> Tile:
	if not tiles.has(k): var t := Tile.new(); t.key = k; t.centre = Vector3((k.x + 0.5) * TILE, 0, (k.y + 0.5) * TILE); tiles[k] = t
	return tiles[k]

func _chunk(k: Vector2i) -> Chunk:
	if not chunks.has(k): var c := Chunk.new(); c.key = k; c.centre = Vector3((k.x + 0.5) * CHUNK, 0, (k.y + 0.5) * CHUNK); c.tile = _tile(Vector2i(floori(c.centre.x / TILE), floori(c.centre.z / TILE))); c.tile.chunks.append(c); chunks[k] = c
	return chunks[k]

func _mesh_node(n: String, mat: Material, mesh: Mesh = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); mi.mesh = mesh if mesh else load("res://assets/city/%s.res" % n); mi.material_override = mat
	var o: Vector3 = world.data.index.city[n].o; mi.position = o; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mi.name = n; return mi

func model(n: String) -> Mesh:
	if not _models.has(n): _models[n] = load("res://assets/models/%s.res" % n)
	return _models[n]

func apply(q: Dictionary) -> void:
	hero = q.hero; _tree_share = q.trees
	for n in ["sedan", "taxi", "suv", "van", "truck"]: world.mats.hero(n).set_shader_parameter("near_cut", hero)
	lod0_range = q.lod0; lite_range = maxf(900.0, q.lod0 * 1.5); _prop_scale = q.props
	_trees = _alive(_trees); _scaled = _alive(_scaled)              # entries of released chunks are dropped here
	for t: MultiMeshInstance3D in _trees: t.multimesh.visible_instance_count = int(t.multimesh.instance_count * _tree_share)
	for g in _scaled: g.visibility_range_end = float(g.get_meta("r")) * _prop_scale

func _alive(a: Array[GeometryInstance3D]) -> Array[GeometryInstance3D]:
	var keep: Array[GeometryInstance3D] = []
	for i in a.size(): if is_instance_valid(a[i]): keep.append(a[i])
	return keep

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
		for c: Chunk in _full:
			if maxf(absf(eye.x - c.centre.x), absf(eye.z - c.centre.z)) > 128.0 + hero + 20.0: continue
			for q: Array in c.parked:
				var p: Vector4 = q[1]
				if Vector3(p.x, p.y, p.z).distance_to(eye) >= hero: continue
				var co := cos(p.w); var si := sin(p.w); b[q[0]] += PackedFloat32Array([co, 0.0, si, p.x, 0.0, 1.0, 0.0, p.y, -si, 0.0, co, p.z, 1.0, 1.0, 1.0, 1.0, q[2], 0.0, -1.0, 0.0])
	for n: String in b:
		var mm: MultiMesh = _near[n]; var f: PackedFloat32Array = b[n]; var k := mini(f.size() / 20, 64); mm.visible_instance_count = k
		if k: f.resize(64 * 20); mm.buffer = f

func _box_dist(p: Vector3, c: Vector3, half: float, free: float) -> float:
	return Vector3(maxf(0.0, absf(p.x - c.x) - half), maxf(0.0, p.y - free), maxf(0.0, absf(p.z - c.z) - half)).length()

func _plan() -> void:
	var p := world.camera.global_position; var todo: Array[Chunk] = []
	for t: Tile in tiles.values():
		t.d = _box_dist(p, t.centre, TILE * 0.5, 120.0)
		if t.d < lite_range: t.want = true
		elif t.d > lite_range * 1.2: t.want = false                # hysteresis: no flicker at the border
		if not t.want:
			if t.ready or t.chunks.any(func(c: Chunk) -> bool: return c.base != null): _drop_tile(t)
			continue
		for c in t.chunks:
			c.d = _box_dist(p, c.centre, CHUNK * 0.5, 60.0)
			if c.d < lod0_range: c.want = true
			elif c.d > lod0_range * 1.18: c.want = false
			if c.base == null or c.want and c.full == null: todo.append(c)
			elif not c.want and c.full != null: _unload(c)
		if not t.ready and t.chunks.all(func(c: Chunk) -> bool: return c.base != null): _show_tile(t)
	todo.sort_custom(func(a: Chunk, b: Chunk) -> bool: return a.d + (0.0 if a.base == null else 300.0) < b.d + (0.0 if b.base == null else 300.0))
	var busy: Array[Chunk] = []
	for c in _queue: if c.job: busy.append(c)
	for c in todo: if not c.job: busy.append(c)
	_queue = busy

func _pump() -> void:
	var flight := 0; var budget := Time.get_ticks_usec() + 3000; var done: Array[Chunk] = []
	for c in _queue:
		if c.job == 0:
			if flight >= FLIGHTS: break
			c.job = 1 if c.base == null else 2
			for k: String in (["bld1", "groundf", "occ"] if c.job == 1 else DETAIL):
				var n := "%s_%d_%d" % [k, c.key.x, c.key.y]
				if world.data.index.city.has(n): c.pending.append(n); ResourceLoader.load_threaded_request("res://assets/city/%s.res" % n)
			flight += 1; continue
		flight += 1
		if Time.get_ticks_usec() < budget and c.pending.all(func(n: String) -> bool: return ResourceLoader.load_threaded_get_status("res://assets/city/%s.res" % n) == ResourceLoader.THREAD_LOAD_LOADED):
			if c.job == 1: _attach_lite(c)
			else: _attach(c)
			c.pending.clear(); c.job = 0; done.append(c)
	for c in done: _queue.erase(c)

func _attach_lite(c: Chunk) -> void:
	c.base = Node3D.new(); c.base.visible = c.tile.ready; lite_loaded += 1
	for n in c.pending:
		var r: Resource = ResourceLoader.load_threaded_get("res://assets/city/%s.res" % n)
		if n.begins_with("occ"): var oc := OccluderInstance3D.new(); oc.occluder = r; oc.position = c.centre; c.base.add_child(oc); continue
		var mi := _mesh_node(n, world.mats.ground if n.begins_with("ground") else world.mats.building, r); c.base.add_child(mi); c.lite.append(mi)
	_props(c, 0, c.base); _chunk_trees(c, [2], c.base); add_child(c.base)

func _show_tile(t: Tile) -> void:
	t.ready = true
	for c in t.chunks: c.base.visible = true
	for n in t.far: n.visible = false

func _drop_tile(t: Tile) -> void:
	t.ready = false
	for n in t.far: n.visible = true
	for c in t.chunks:
		c.want = false
		if c.full: _unload(c)
		if c.base: c.base.queue_free(); c.base = null; c.lite.clear(); c.far_trees.clear(); lite_loaded -= 1

func _attach(c: Chunk) -> void:
	c.full = Node3D.new(); c.full.name = "chunk_%d_%d" % [c.key.x, c.key.y]; _full.append(c)
	for n in c.pending:
		var mi := _mesh_node(n, world.mats.building if n.begins_with("bld") else world.mats.ground, ResourceLoader.load_threaded_get("res://assets/city/%s.res" % n))
		if n.begins_with("marks"): mi.visibility_range_end = 900.0
		c.full.add_child(mi)
	_props(c, 1, c.full); _chunk_trees(c, [0, 1], c.full); c.base.add_child(c.full); loaded += 1
	for m in c.lite: m.visible = false
	for m in c.far_trees: m.visibility_range_begin = TREE_LOD[1][1]

func _unload(c: Chunk) -> void:
	c.full.queue_free(); c.full = null; _full.erase(c); loaded -= 1
	for m in c.lite: m.visible = true
	for m in c.far_trees: m.visibility_range_begin = 0.0

func is_idle() -> bool:
	return _queue.is_empty() and tiles.values().all(func(t: Tile) -> bool: return not t.want or t.ready)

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
			elif kind == "blade": cu = Color(a[i + 5], 0, 0, 0)
			elif s[4] == "person": cu = Color(0, 0, h % 1024, 0)
			if kind == "stander": mdl = PedestrianManager.PEOPLE[h % 4] + "_h1"
			if not sets.has(mdl): sets[mdl] = [[] as Array[Transform3D], PackedColorArray()]
			if kind == "fire_escape":
				for f in range(1, int(a[i + 5])): sets[mdl][0].append(Transform3D(Basis(Vector3.UP, yaw).scaled_local(Vector3(1, sc / 3.3, 1)), Vector3(a[i], a[i + 1] + sc * f, a[i + 2]))); sets[mdl][1].append(cu)
			else: sets[mdl][0].append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc), Vector3(a[i], a[i + 1], a[i + 2]))); sets[mdl][1].append(cu)
		for m: String in sets: _multimesh(model(m), sets[m][0], sets[m][1], world.mats.hero(m.get_slice("_", 0)) if m.ends_with("_h1") else world.mats.person if s[4] == "person" else (world.mats.tree if s[4] == "tree" else world.mats.blade if s[4] == "blade" else world.mats.prop), s[1], s[3], parent)

func _parked(c: Chunk, parent: Node) -> void:
	var spots: Array = world.net.parking_in(c.key); var sets := {}; c.parked.clear()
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

const TREE_LOD := [[0.0, 190.0], [190.0, 400.0], [0.0, 9000.0]]

func _tree_xf(a: PackedFloat32Array, i: int) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, a[i + 3]).scaled(Vector3(a[i + 4], a[i + 4] * (0.9 + 0.2 * fmod(a[i + 3] * 7.0, 1.0)), a[i + 4])), Vector3(a[i], a[i + 1], a[i + 2]))

func _forest(a: PackedFloat32Array, order: PackedInt32Array, sp: int, lods: Array, parent: Node) -> Array[MultiMeshInstance3D]:
	var xf: Array[Transform3D] = []; var cu := PackedColorArray(); var out: Array[MultiMeshInstance3D] = []
	for i in order: if i % 2 == sp: xf.append(_tree_xf(a, i * 7)); cu.append(Color(0, 0, 0, 0))
	if xf.is_empty(): return out
	for l: int in lods:
		var mi := _multimesh(model("tree%s%d" % ["" if sp == 0 else "b", l]), xf, cu, world.mats.tree, TREE_LOD[l][1], l < 2, parent); _scaled.erase(mi); _trees.append(mi)
		mi.visibility_range_begin = TREE_LOD[l][0]; mi.visibility_range_end = TREE_LOD[l][1]; mi.multimesh.visible_instance_count = int(xf.size() * _tree_share); out.append(mi)
	return out

func _chunk_trees(c: Chunk, lods: Array, parent: Node) -> void:
	var d: Dictionary = world.data.props["tree"]
	if not d.has(c.key): return
	var a: PackedFloat32Array = d[c.key]; var order := PackedInt32Array(range(a.size() / 7))
	for sp in 2:
		var m := _forest(a, order, sp, lods, parent)
		if lods[0] == 2: c.far_trees.append_array(m)

func _tile_trees(t: Tile) -> void:
	var a := PackedFloat32Array(); var d: Dictionary = world.data.props["tree"]
	for c in t.chunks: if d.has(c.key): a.append_array(d[c.key])
	var ix := range(a.size() / 7); var rng := RandomNumberGenerator.new(); rng.seed = 5                       # shuffled, so that drawing a share of them thins the whole tile evenly
	for i in range(ix.size() - 1, 0, -1): var j := rng.randi_range(0, i); var q: int = ix[i]; ix[i] = ix[j]; ix[j] = q
	for sp in 2: t.far.append_array(_forest(a, PackedInt32Array(ix), sp, [2], self))
