class_name ForestWorld
extends Node3D
## Лесная карта сцен 2–10: лагерь, тропы, колея к дому, дом. Строится по семени за пару секунд, всегда одинаково.

const SEED := 20417
const X0 := -112.0
const X1 := 112.0
const Z0 := -262.0
const Z1 := 74.0
const STEP := 2.0
const HOUSE := Vector2(10, -217)
const FALLEN := Vector2(-48, -30)
const STEPS := Vector2(28, -27)
const TRACK := [Vector2(3, -8), Vector2(-2, -18), Vector2(-9, -32), Vector2(3, -56), Vector2(21, -80), Vector2(13, -110), Vector2(-9, -136), Vector2(-7, -166), Vector2(5, -188), Vector2(9, -202)]
## въезд в лагерь; заканчивается там, где начинается TRACK, и идёт в ту же сторону — иначе на стыке рвётся рисунок колеи
const ROAD := [Vector2(80, 80), Vector2(52, 56), Vector2(30, 34), Vector2(18, 16), Vector2(9.5, 7), Vector2(4.9, -0.5), Vector2(3, -8)]
const YARD := [Vector2(9, -202), Vector2(-6, -200), Vector2(-28, -204), Vector2(-62, -198), Vector2(-118, -206)]
const TRAILS := [[Vector2(-3, -3), Vector2(-14, -9), Vector2(-28, -17), Vector2(-40, -23), Vector2(-48, -30)], [Vector2(4, -4), Vector2(12, -13), Vector2(21, -21), Vector2(28, -27)]]
## части карты, которые сцена открывает игроку, кроме самой поляны: колея, двор дома, тропы 0 и 1
const ZONES := ["track", "house", 0, 1]
## большие деревья у дома, за которыми прячутся
const COVER := [Vector2(-3.5, -194.5), Vector2(20.5, -196.0)]

signal progress(v: float)

var _ready_h := false

var env: NightEnv
var scatter: Scatter
var fire: Campfire
var house: House
var car: Car
var curve := Curve2D.new()          ## колея лагерь -> дом
var tent_ours: Tent
var tent_friends: Tent
var fallen_tree: Node3D
var focus: Node3D                   ## вокруг кого подгружается растительность
var open: Array = ZONES             ## что открыто игроку сейчас
var track_from := 0.0               ## с какого метра открыта колея

var _nx := int((X1 - X0) / STEP) + 1
var _nz := int((Z1 - Z0) / STEP) + 1
var _h := PackedFloat32Array()
var _road := Curve2D.new()
var _yard := Curve2D.new()
var _trails: Array[Curve2D] = []
var _trunks: Dictionary = {}
var _n1 := FastNoiseLite.new()
var _n2 := FastNoiseLite.new()
var _sparse := RandomNumberGenerator.new()


func build() -> void:
	var tm := Time.get_ticks_msec()
	_n1.seed = SEED
	_n1.frequency = 0.011
	_n2.seed = SEED + 1
	_n2.frequency = 0.055
	_sparse.seed = SEED + 2
	_smooth(curve, TRACK)
	_smooth(_road, ROAD)
	_smooth(_yard, YARD)
	for t: Array in TRAILS:
		var c := Curve2D.new()
		_smooth(c, t)
		_trails.append(c)
	env = NightEnv.new()
	add_child(env)
	progress.emit(0.08)
	await get_tree().process_frame
	_heights()
	progress.emit(0.2)
	await get_tree().process_frame
	_terrain()
	progress.emit(0.4)
	await get_tree().process_frame
	scatter = Scatter.new()
	add_child(scatter)
	Flora.setup(scatter)
	progress.emit(0.55)
	await get_tree().process_frame
	_plant()
	progress.emit(0.75)
	await get_tree().process_frame
	_camp()
	var hs := House.new()
	hs.position = ground(Vector3(HOUSE.x, 0, HOUSE.y))
	add_child(hs)
	house = hs
	progress.emit(0.92)
	await get_tree().process_frame
	scatter.track(Vector3.ZERO, true)
	progress.emit(1.0)
	print("[forest] построен за %d мс, стволов с коллизией: %d" % [Time.get_ticks_msec() - tm, _trunk_count()])


func _trunk_count() -> int:
	var n := 0
	for k: Vector2i in _trunks:
		n += _trunks[k].size()
	return n


static func _smooth(c: Curve2D, pts: Array) -> void:
	c.bake_interval = 0.6
	for i in pts.size():
		var a: Vector2 = pts[maxi(i - 1, 0)]
		var b: Vector2 = pts[mini(i + 1, pts.size() - 1)]
		var t := (b - a) / 6.0
		c.add_point(pts[i], -t, t)


# --- рельеф ---

func _heights() -> void:
	_h.resize(_nx * _nz)
	var hh := _base(HOUSE) * 0.4
	for j in _nz:
		for i in _nx:
			var p := Vector2(X0 + i * STEP, Z0 + j * STEP)
			var y := _base(p)
			var dt := p.distance_to(curve.get_closest_point(p))
			dt = minf(dt, minf(p.distance_to(_road.get_closest_point(p)), p.distance_to(_yard.get_closest_point(p))))
			var soft := _n1.get_noise_2d(p.x, p.y) * 1.7
			y = lerpf(soft, y, smoothstep(2.0, 11.0, dt))
			y = lerpf(0.0, y, smoothstep(12.0, 24.0, p.length()))
			y = lerpf(hh, y, smoothstep(13.0, 26.0, p.distance_to(HOUSE)))
			y += smoothstep(22.0, 70.0, _outside(p)) * 7.0
			_h[j * _nx + i] = y
	_ready_h = true


func _base(p: Vector2) -> float:
	return _n1.get_noise_2d(p.x, p.y) * 3.4 + _n2.get_noise_2d(p.x, p.y) * 0.55


func height(x: float, z: float) -> float:
	if _h.is_empty() or _h.size() < _nx * _nz or not _ready_h:
		return 0.0                # рельеф ещё считается
	if house != null and absf(x - HOUSE.x) < House.HALF.x + 0.05 and absf(z - HOUSE.y) < House.HALF.y + 0.05:
		return house.position.y + House.FLOOR
	var u := clampf((x - X0) / STEP, 0.0, _nx - 1.001)
	var v := clampf((z - Z0) / STEP, 0.0, _nz - 1.001)
	var i := int(u)
	var j := int(v)
	u -= i
	v -= j
	var a := _h[j * _nx + i]
	var b := _h[j * _nx + i + 1]
	var c := _h[(j + 1) * _nx + i]
	var d := _h[(j + 1) * _nx + i + 1]
	if u + v <= 1.0:
		return a + (b - a) * u + (c - a) * v
	return d + (c - d) * (1.0 - u) + (b - d) * (1.0 - v)


func ground(p: Vector3) -> Vector3:
	return Vector3(p.x, height(p.x, p.z), p.z)


func at(p: Vector2) -> Vector3:
	return Vector3(p.x, height(p.x, p.y), p.y)


## Ближайшая открытая зона: [насколько точка снаружи (<= 0 — внутри), середина зоны].
func fence(p: Vector2, zones := open) -> Array:
	var best := [p.length() - 17.0, Vector2.ZERO]
	for z: Variant in zones:
		var c := HOUSE
		var r := 31.0
		if z is int:
			c = _trails[z].get_closest_point(p)
			r = 7.0
		elif z == "track":
			c = curve.sample_baked(maxf(curve.get_closest_offset(p), track_from))
			r = 7.5
		if p.distance_to(c) - r < best[0]:
			best = [p.distance_to(c) - r, c]
	return best


## Расстояние до мест, где вообще бывает игрок: дальше лес реже и без коллизий.
func _outside(p: Vector2) -> float:
	return fence(p, ZONES)[0]


func _terrain() -> void:
	var body := StaticBody3D.new()
	body.name = "Ground"
	body.set_meta("surface", "dirt")
	add_child(body)
	var mat := Mats.ground(true, 0.75)
	var strip := 28
	var j0 := 0
	while j0 < _nz - 1:
		var j1 := mini(j0 + strip, _nz - 1)
		var V := PackedVector3Array()
		var N := PackedVector3Array()
		var C := PackedColorArray()
		var U := PackedVector2Array()
		var U2 := PackedVector2Array()
		var I := PackedInt32Array()
		for j in range(j0, j1 + 1):
			for i in _nx:
				var x := X0 + i * STEP
				var z := Z0 + j * STEP
				var k := j * _nx + i
				V.append(Vector3(x, _h[k], z))
				var hl := _h[j * _nx + maxi(i - 1, 0)]
				var hr := _h[j * _nx + mini(i + 1, _nx - 1)]
				var hu := _h[maxi(j - 1, 0) * _nx + i]
				var hd := _h[mini(j + 1, _nz - 1) * _nx + i]
				N.append(Vector3(hl - hr, STEP * 2.0, hu - hd).normalized())
				U.append(Vector2(x, z))
				var a := _track_attr(Vector2(x, z))
				U2.append(Vector2(a[0], a[1]))
				C.append(Color(a[2] * 0.5 + 0.5, a[3] * 0.5 + 0.5, minf(absf(a[0]) / 8.0, 1.0), _bare(Vector2(x, z))))
		for j in j1 - j0:
			for i in _nx - 1:
				var a := j * _nx + i
				I.append_array([a, a + 1, a + _nx, a + 1, a + _nx + 1, a + _nx])
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = V
		arr[Mesh.ARRAY_NORMAL] = N
		arr[Mesh.ARRAY_COLOR] = C
		arr[Mesh.ARRAY_TEX_UV] = U
		arr[Mesh.ARRAY_TEX_UV2] = U2
		arr[Mesh.ARRAY_INDEX] = I
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		m.surface_set_material(0, mat)
		var mi := MeshInstance3D.new()
		mi.mesh = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		# форма для физики — из тех же точек, без чтения сетки обратно из видеопамяти
		var faces := PackedVector3Array()
		faces.resize(I.size())
		for k in I.size():
			faces[k] = V[I[k]]
		var ground := ConcavePolygonShape3D.new()
		ground.set_faces(faces)
		var cs := CollisionShape3D.new()
		cs.shape = ground
		body.add_child(cs)
		j0 = j1


## Ближайшая колея: [расстояние со знаком, путь, dir.x, dir.y]
func _track_attr(p: Vector2) -> Array:
	var best := [8.0, 0.0, 0.0, 1.0]
	var bd := 1e9
	for c: Curve2D in [curve, _road, _yard]:
		var o := c.get_closest_offset(p)
		var q := c.sample_baked(o)
		var d := p.distance_to(q)
		if d < bd:
			bd = d
			var L := c.get_baked_length()
			var t := (c.sample_baked(minf(o + 0.5, L)) - c.sample_baked(maxf(o - 0.5, 0.0))).normalized()
			var side := signf((p - q).cross(t))
			if (o <= 0.05 or o >= L - 0.05) and d > 1.0:
				d = maxf(d, 3.0)
			best = [clampf(d * (side if side != 0.0 else 1.0), -8.0, 8.0), o, t.x, t.y]
	return best


func _bare(p: Vector2) -> float:
	var v := 1.0 - smoothstep(4.0, 10.5, p.length())
	v = maxf(v * 0.85, (1.0 - smoothstep(9.0, 17.0, p.distance_to(HOUSE))) * 0.95)
	for t in _trails:
		v = maxf(v, 0.62 * (1.0 - smoothstep(0.3, 2.0, p.distance_to(t.get_closest_point(p)))))
	return v


# --- растительность ---

func _plant() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = SEED
	var body: Dictionary = {}
	var s := 3.05
	var z := Z0 + 2.0
	while z < Z1 - 2.0:
		var x := X0 + 2.0
		while x < X1 - 2.0:
			var p := Vector2(x + r.randf_range(-1.25, 1.25), z + r.randf_range(-1.25, 1.25))
			x += s
			if r.randf() < 0.1 or not _free(p, 1.0):
				continue
			var sp := Flora.pick(r)
			_tree(sp, p, r, 1.0, body)
		z += s
	for p: Vector2 in COVER:
		_tree("pine_a", p, r, 1.35, body)
	# подлесок гуще у троп, где его видно
	var cellz := Z0 + 4.0
	while cellz < Z1 - 4.0:
		var cellx := X0 + 4.0
		while cellx < X1 - 4.0:
			var c := Vector2(cellx + 2.0, cellz + 2.0)
			var rd := _outside(c)
			var n := 9 if rd < 0.0 else (5 if rd < 10.0 else 1)
			for i in n:
				var p := Vector2(cellx + r.randf() * 4.0, cellz + r.randf() * 4.0)
				if _free(p, 0.25):
					Flora.scatter_under(scatter, at(p) - Vector3(0, 0.02, 0), r, 1.0)
			cellx += 4.0
		cellz += 4.0


func _tree(sp: String, p: Vector2, r: RandomNumberGenerator, sc: float, bodies: Dictionary) -> void:
	var pos := at(p) - Vector3(0, 0.08, 0)
	var rad := Flora.tree(scatter, sp, pos, r, sc)
	if _outside(p) > 6.0:
		return
	var k := Vector2i(floori(p.x / 4.0), floori(p.y / 4.0))
	if not _trunks.has(k):
		_trunks[k] = []
	_trunks[k].append(Vector3(p.x, p.y, rad))
	var bk := Vector2i(floori(p.x / 24.0), floori(p.y / 24.0))
	if not bodies.has(bk):
		var b := StaticBody3D.new()
		b.set_meta("surface", "wood")
		add_child(b)
		bodies[bk] = b
	var cs := CollisionShape3D.new()
	var cy := CylinderShape3D.new()
	cy.radius = rad
	cy.height = 5.0
	cs.shape = cy
	cs.position = pos + Vector3(0, 2.3, 0)
	(bodies[bk] as StaticBody3D).add_child(cs)


func _free(p: Vector2, pad: float) -> bool:
	if p.distance_to(Vector2(-5.6, -4.4)) < 2.3 or p.distance_to(Vector2(5.4, -5.6)) < 2.0:
		return false              # места палаток
	if p.distance_to(Vector2(-0.9, -196.0)) < 2.6 or p.distance_to(Vector2(17.6, -197.4)) < 2.2:
		return false              # здесь останавливается тот, кто принюхивается
	if p.length() < 9.4 + pad + _n2.get_noise_2d(p.x * 3.0, p.y * 3.0) * 2.0:
		return pad < 0.5 and p.length() > 4.5 and _sparse.randf() < 0.35 and p.distance_to(Vector2(9, 8)) > 3.0
	if p.distance_to(Vector2(10.5, 8.5)) < 3.2 + pad:
		return false
	if p.distance_to(curve.get_closest_point(p)) < 1.7 + pad * 0.9 or p.distance_to(_road.get_closest_point(p)) < 1.8 + pad or p.distance_to(_yard.get_closest_point(p)) < 1.9 + pad:
		return false
	for t in _trails:
		if p.distance_to(t.get_closest_point(p)) < 0.7 + pad * 0.7:
			return false
	if p.distance_to(FALLEN) < 3.4 + pad or p.distance_to(STEPS) < 2.0 + pad:
		return false
	var h := (p - HOUSE).abs()
	if h.x < 8.6 + pad * 2.0 and h.y < 6.6 + pad * 2.0:
		return false
	if p.y > HOUSE.y and p.y < HOUSE.y + 19.0 and absf(p.x - HOUSE.x) < 11.0:
		return false
	for c: Vector2 in COVER:
		if p.distance_to(c) < 2.2 + pad:
			return false
	return true


## Ближайшие стволы — чтобы NPC их обходили.
func trunks_near(p: Vector2) -> Array:
	var out := []
	var k := Vector2i(floori(p.x / 4.0), floori(p.y / 4.0))
	for j in range(-1, 2):
		for i in range(-1, 2):
			var c := Vector2i(k.x + i, k.y + j)
			if _trunks.has(c):
				out.append_array(_trunks[c])
	return out


# --- лагерь ---

func prop(n: String, pos: Vector3, yaw := 0.0, scl := 1.0, collide := Vector3.ZERO, sub := "") -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = Mats.prop_mesh(n, sub)
	m.position = pos
	m.rotation.y = yaw
	m.scale = Vector3(scl, scl, scl)
	add_child(m)
	if collide != Vector3.ZERO:
		var b := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var bx := BoxShape3D.new()
		bx.size = collide
		cs.shape = bx
		cs.position.y = collide.y / 2.0
		b.add_child(cs)
		m.add_child(b)
	return m


func _camp() -> void:
	fire = Campfire.new()
	fire.position = at(Vector2.ZERO)
	add_child(fire)
	car = Car.new()
	car.kind = "wagon"
	car.position = at(Vector2(10.6, 8.4))
	car.rotation.y = deg_to_rad(-130.0)
	add_child(car)
	# сиденья вокруг костра
	prop("dead_tree_trunk", at(Vector2(0.0, 2.35)) - Vector3(0, 0.0, 0), 0.08, 1.35, Vector3(3.0, 0.3, 0.3)).scale = Vector3(1.35, 2.2, 2.05)
	prop("dead_tree_trunk", at(Vector2(0.15, -2.45)), 3.05, 1.35, Vector3(3.0, 0.3, 0.3)).scale = Vector3(1.35, 2.2, 2.05)
	prop("metal_toolbox", at(Vector2(7.7, 6.0)), 0.6)
	prop("plastic_thermos", at(Vector2(-1.7, 2.75)), 1.0)
	prop("Ukulele_01", at(Vector2(2.35, -2.2)) + Vector3(0, 0.05, 0), 0.4)
	prop("wooden_crate_01", at(Vector2(3.4, -1.3)), 0.5, 0.8, Vector3(0.5, 0.4, 0.5))
	prop("cardboard_box_01", at(Vector2(3.6, -0.4)), 0.1, 0.9)
	tent_friends = Tent.new()
	tent_friends.kind = "tent_green"
	tent_friends.position = at(Vector2(5.4, -5.6))
	tent_friends.rotation.y = deg_to_rad(-44.0)
	add_child(tent_friends)
	tent_ours = Tent.new()
	tent_ours.kind = "tent_blue"
	tent_ours.position = at(Vector2(-5.6, -4.4))
	tent_ours.rotation.y = deg_to_rad(52.0)
	add_child(tent_ours)
	# упавшее дерево
	fallen_tree = Node3D.new()
	fallen_tree.position = at(FALLEN)
	fallen_tree.rotation.y = 0.5
	add_child(fallen_tree)
	var t := MeshInstance3D.new()
	t.mesh = Mats.prop_mesh("dead_tree_trunk_02")
	t.scale = Vector3(1.5, 0.85, 0.95)
	fallen_tree.add_child(t)
	var tb := StaticBody3D.new()
	var ts := CollisionShape3D.new()
	var tx := BoxShape3D.new()
	tx.size = Vector3(6.0, 0.8, 0.8)
	ts.shape = tx
	ts.position.y = 0.4
	tb.add_child(ts)
	fallen_tree.add_child(tb)
	# мелочь по пути
	for q: Array in [[Vector2(18.5, -79.0), "old_tyre", 0.3], [Vector2(-11.8, -137.5), "rubber_boots", 1.2], [Vector2(-9.6, -163.0), "vintage_suitcase", 2.0], [Vector2(16.4, -108.5), "metal_jerrycan", 0.4]]:
		prop(q[1], at(q[0]), q[2])


func _process(_dt: float) -> void:
	if is_instance_valid(focus):
		var p := focus.global_position
		RenderingServer.global_shader_parameter_set("viewer_pos", p)
		scatter.track(p)
