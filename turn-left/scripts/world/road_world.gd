class_name RoadWorld
extends Node3D
## Ночная дорога для сцен 1 и 10. Участок длиной L повторяется: пока идёт разговор, машина незаметно
## переставляется на один период назад, поэтому карта маленькая, а ехать можно сколько нужно.

const L := 300.0
const Z_START := 160.0
const TURN_Z := -1000.0             ## сцена 1: здесь ответвление в лес
const HW := 3.4                     ## полуширина асфальта
const STEP := 2.0

signal progress(v: float)

var asphalt := true                 ## true — трасса с развилкой, false — лесная колея финала
var env: NightEnv
var scatter: Scatter
var focus: Node3D
var main := RoadPath.new()
var branch: RoadPath
var sign_node: Node3D
var _sign_at := Vector2(1e9, 0)
var _n := FastNoiseLite.new()
var _trunks: Dictionary = {}


## Осевая линия, точки через STEP метров.
class RoadPath extends RefCounted:
	var pts := PackedVector3Array()

	func length() -> float:
		return (pts.size() - 1) * RoadWorld.STEP

	func pos(s: float) -> Vector3:
		var f := clampf(s / RoadWorld.STEP, 0.0, pts.size() - 1.001)
		var i := int(f)
		return pts[i].lerp(pts[i + 1], f - i)

	func dir(s: float) -> Vector3:
		return (pos(s + 1.5) - pos(s - 1.5)).normalized()

	## [расстояние со знаком (+ справа), путь s]
	func near(p: Vector2) -> Array:
		var bd := 1e9
		var bi := 0
		for i in pts.size():
			var d := p.distance_squared_to(Vector2(pts[i].x, pts[i].z))
			if d < bd:
				bd = d
				bi = i
		var best := [1e9, 0.0]
		for i in range(maxi(bi - 1, 0), mini(bi + 1, pts.size() - 1)):
			var a := Vector2(pts[i].x, pts[i].z)
			var b := Vector2(pts[i + 1].x, pts[i + 1].z)
			var t := clampf((p - a).dot(b - a) / (b - a).length_squared(), 0.0, 1.0)
			var q := a.lerp(b, t)
			var d := p.distance_to(q)
			if d < absf(best[0]):
				best = [d * (1.0 if (b - a).cross(p - q) > 0.0 else -1.0), (i + t) * RoadWorld.STEP]
		return best


func z_end() -> float:
	return TURN_Z - 130.0 if asphalt else -800.0


func road_x(z: float) -> float:
	var t := TAU * z / L
	var k := 1.0 if asphalt else 0.5
	return (20.0 * sin(t) + 5.0 * sin(t * 2.0 + 1.0)) * k


func road_y(z: float) -> float:
	var t := TAU * z / L
	return 0.9 * sin(t + 2.0) + 0.35 * sin(t * 3.0) + (0.0 if asphalt else 0.12 * sin(t * 11.0))


## Периодический шум: вдоль дороги идём по окружности.
func _noise(x: float, z: float, k: float) -> float:
	var t := TAU * z / L
	return _n.get_noise_3d(cos(t) * L / TAU * k, sin(t) * L / TAU * k, x * k)


func build() -> void:
	var tm := Time.get_ticks_msec()
	_n.seed = 5
	_n.frequency = 0.05
	var z := Z_START
	var p := Vector3(road_x(z), road_y(z), z)
	while p.z > z_end():
		main.pts.append(p)
		var slope := (road_x(p.z - 1.0) - road_x(p.z + 1.0)) / 2.0
		var d := Vector3(slope, 0, -1.0).normalized() * STEP
		p = Vector3(road_x(p.z + d.z), road_y(p.z + d.z), p.z + d.z)
	if asphalt:
		_make_branch()
	env = NightEnv.new()
	add_child(env)
	progress.emit(0.1)
	await get_tree().process_frame
	_terrain()
	progress.emit(0.45)
	await get_tree().process_frame
	if asphalt:
		_asphalt()
	scatter = Scatter.new()
	add_child(scatter)
	Flora.setup(scatter)
	progress.emit(0.6)
	await get_tree().process_frame
	_plant()
	progress.emit(0.9)
	await get_tree().process_frame
	if asphalt:
		_junction()
	scatter.track(main.pos(200.0), true)
	progress.emit(1.0)
	print("[road] построена за %d мс" % (Time.get_ticks_msec() - tm))


func _make_branch() -> void:
	branch = RoadPath.new()
	var s := main_s(TURN_Z + 9.0)
	var p := main.pos(s)
	var h := main.dir(s)
	var a := atan2(-h.x, -h.z)
	var y0 := p.y
	for i in 72:
		branch.pts.append(Vector3(p.x, lerpf(y0, 0.5 + 0.25 * sin(i * 0.23), smoothstep(6.0, 20.0, i)), p.z))
		if i < 12:
			a += deg_to_rad(80.0) / 12.0 * (0.5 + float(i) / 11.0)
		else:
			a += sin(i * 0.21) * 0.035
		p += Vector3(-sin(a), 0, -cos(a)) * STEP
	var bd := branch.dir(40.0)
	var c := branch.pos(40.0) + Vector3(-bd.z, 0, bd.x) * 3.0 - bd * 3.0
	_sign_at = Vector2(c.x, c.z)


## Путь s на главной дороге для данного z.
func main_s(z: float) -> float:
	var a := 0
	var b := main.pts.size() - 1
	while b - a > 1:
		var m := (a + b) / 2
		if main.pts[m].z > z:
			a = m
		else:
			b = m
	return (a + (main.pts[a].z - z) / maxf(main.pts[a].z - main.pts[b].z, 0.01)) * STEP


func _slope(z: float) -> float:
	return (road_x(z + 1.0) - road_x(z - 1.0)) / 2.0


func height(x: float, z: float) -> float:
	var sl := _slope(z)
	var d := absf(x - road_x(z)) / sqrt(1.0 + sl * sl)
	var y := road_y(z)
	var hw := HW if asphalt else 1.6
	if d < hw + 0.3:
		return y - (0.05 if asphalt else 0.0)
	var h := y - 0.05
	h -= (0.42 if asphalt else 0.16) * exp(-pow((d - hw - 2.0) / 0.95, 2.0))
	h += smoothstep(hw + 2.6, hw + 14.0, d) * (1.1 + _noise(x, z, 1.0) * 2.2) + _noise(x, z, 4.0) * 0.18 * smoothstep(hw + 0.3, hw + 2.0, d)
	if branch != null and z < TURN_Z + 40.0 and x < road_x(z) + 2.0:
		var b := branch.near(Vector2(x, z))
		var db := absf(b[0])
		if db < 7.0:
			h = lerpf(branch.pos(b[1]).y - 0.03, h, smoothstep(2.0, 7.0, db))
	return h


func _terrain() -> void:
	var mat := Mats.ground(true, 0.85)
	var z0 := Z_START
	while z0 > z_end():
		var z1 := maxf(z0 - 60.0, z_end())
		var near_turn := asphalt and z0 < TURN_Z + 130.0
		var u0 := -124.0 if near_turn else -48.0
		var cols := int((48.0 - u0) / 2.0) + 1
		var rows := int((z0 - z1) / 2.0) + 1
		var V := PackedVector3Array()
		var C := PackedColorArray()
		var U := PackedVector2Array()
		var U2 := PackedVector2Array()
		var I := PackedInt32Array()
		var N := PackedVector3Array()
		for j in rows:
			var z := z0 - j * 2.0
			var cx := road_x(z)
			var sl := _slope(z)
			var md := Vector2(-sl, -1.0).normalized()
			for i in cols:
				var x := cx + u0 + i * 2.0
				var y := height(x, z)
				V.append(Vector3(x, y, z))
				N.append(Vector3(height(x - 1.0, z) - height(x + 1.0, z), 2.0, height(x, z - 1.0) - height(x, z + 1.0)).normalized())
				# земля дороги повторяется с периодом L
				U.append(Vector2(x, fposmod(z, L)) if not asphalt or z > -L * 2.0 else Vector2(x, z))
				var d := (x - cx) / sqrt(1.0 + sl * sl)
				var s := -z
				var t := md
				if asphalt:
					d = 8.0
					if near_turn:
						var b := branch.near(Vector2(x, z))
						if b[1] > 5.0 or absf(b[0]) < 2.5:
							d = b[0]
							s = b[1]
							var bd := branch.dir(s)
							t = Vector2(bd.x, bd.z).normalized()
				d = clampf(d, -8.0, 8.0)
				U2.append(Vector2(d, s))
				var bare := 0.75 * (1.0 - smoothstep(HW, HW + 1.6, absf(x - cx))) if asphalt else 0.0
				C.append(Color(t.x * 0.5 + 0.5, t.y * 0.5 + 0.5, absf(d) / 8.0, bare))
		for j in rows - 1:
			for i in cols - 1:
				var a := j * cols + i
				I.append_array([a, a + cols, a + 1, a + 1, a + cols, a + cols + 1])
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = V
		arr[Mesh.ARRAY_NORMAL] = N
		arr[Mesh.ARRAY_COLOR] = C
		arr[Mesh.ARRAY_TEX_UV] = U
		arr[Mesh.ARRAY_TEX_UV2] = U2
		arr[Mesh.ARRAY_INDEX] = I
		_mesh(arr, mat)
		z0 = z1


func _mesh(arr: Array, mat: Material) -> void:
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _asphalt() -> void:
	var mat := Mats.shader("asphalt", {"alb_tex": Mats.map("worn_asphalt", "diff"), "nor_tex": Mats.map("worn_asphalt", "nor"), "arm_tex": Mats.map("worn_asphalt", "arm"), "noise_tex": Mats.noise(), "half_width": HW, "wet": 0.8})
	var us := [-3.8, -1.9, 0.0, 1.9, 3.8]
	var chunk := 40
	var i0 := 0
	while i0 < main.pts.size() - 1:
		var i1 := mini(i0 + chunk, main.pts.size() - 1)
		var V := PackedVector3Array()
		var N := PackedVector3Array()
		var T := PackedFloat32Array()
		var U := PackedVector2Array()
		var I := PackedInt32Array()
		for i in range(i0, i1 + 1):
			var d := main.dir(i * STEP)
			var r := Vector3(-d.z, 0, d.x)
			for u: float in us:
				V.append(main.pts[i] + r * u + Vector3(0, 0.02 - absf(u) * 0.012, 0))
				N.append(Vector3.UP)
				T.append_array([r.x, r.y, r.z, 1.0])
				U.append(Vector2(u, fposmod(-main.pts[i].z, L) if main.pts[i].z > -L * 2.0 else -main.pts[i].z))
		for j in i1 - i0:
			for k in 4:
				var a := j * 5 + k
				# на стыке периодов UV прыгает: пропускаем вырожденный ряд, его закрывает соседний
				I.append_array([a, a + 5, a + 1, a + 1, a + 5, a + 6])
				if absf(U[a].y - U[a + 5].y) > 20.0:
					for q in 6:
						I.remove_at(I.size() - 1)
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = V
		arr[Mesh.ARRAY_NORMAL] = N
		arr[Mesh.ARRAY_TANGENT] = T
		arr[Mesh.ARRAY_TEX_UV] = U
		arr[Mesh.ARRAY_INDEX] = I
		_mesh(arr, mat)
		i0 = i1


func _plant() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 8
	var edge := HW + 3.4 if asphalt else 3.1
	# один период сеем, остальные копируем со сдвигом
	var cell: Array = []
	var zc := 0.0
	while zc > -L + 1.0:
		var u := -46.0
		while u < 46.0:
			var x := u + r.randf_range(-1.6, 1.6)
			var z := zc + r.randf_range(-1.6, 1.6)
			if absf(x) > edge and r.randf() < 0.9:
				cell.append([Flora.pick(r), x, z, r.randi()])
			u += 3.7
		zc -= 3.7
	var under: Array = []
	for i in int(L * 7.0):
		var x := edge * 0.75 + absf(r.randfn(0.0, 7.0))
		under.append([x * (1.0 if r.randf() < 0.5 else -1.0), -r.randf() * L, r.randi()])
	var q := RandomNumberGenerator.new()
	var k0 := -ceili(Z_START / L)
	var k1 := ceili(-z_end() / L)
	for k in range(k0, k1):
		for c: Array in cell:
			var z: float = c[2] - k * L
			if z > Z_START - 1.0 or z < z_end() + 1.0:
				continue
			var x: float = road_x(z) + c[1]
			if not _free(x, z, 2.7):
				continue
			q.seed = c[3]
			var rad := Flora.tree(scatter, c[0], Vector3(x, height(x, z) - 0.08, z), q)
			var kk := Vector2i(floori(x / 8.0), floori(z / 8.0))
			if not _trunks.has(kk):
				_trunks[kk] = []
			_trunks[kk].append(Vector3(x, z, rad))
		for c: Array in under:
			var z: float = c[1] - k * L
			if z > Z_START - 1.0 or z < z_end() + 1.0:
				continue
			var x: float = road_x(z) + c[0]
			if _free(x, z, 1.5):
				q.seed = c[2]
				Flora.scatter_under(scatter, Vector3(x, height(x, z) - 0.02, z), q, 1.0)
	if asphalt:
		# лес вокруг ответвления
		var z := TURN_Z + 60.0
		while z > TURN_Z - 110.0:
			var x := road_x(z) - 48.0
			while x > road_x(z) - 122.0:
				var px := x + r.randf_range(-1.4, 1.4)
				var pz := z + r.randf_range(-1.4, 1.4)
				if _free(px, pz, 2.7) and pz > z_end() + 2.0:
					Flora.tree(scatter, Flora.pick(r), Vector3(px, height(px, pz) - 0.08, pz), r)
				if _free(px + 1.5, pz, 1.4) and pz > z_end() + 2.0:
					Flora.scatter_under(scatter, Vector3(px + 1.5, height(px + 1.5, pz), pz), r, 1.0)
				x -= 3.6
			z -= 3.6


func _free(x: float, z: float, pad: float) -> bool:
	if branch == null or z > TURN_Z + 30.0:
		return true
	if absf(x - road_x(z)) < 9.0 and z < TURN_Z + 16.0 and x < road_x(z):
		return false
	if Vector2(x, z).distance_to(_sign_at) < (4.6 if pad > 2.0 else 1.6):
		return false
	return absf(branch.near(Vector2(x, z))[0]) > pad


func trunks_near(_p: Vector2) -> Array:
	return []


func _place(n: String, p: Vector3, yaw: float, s := 1.0) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = Mats.prop_mesh(n)
	m.position = p
	m.rotation.y = yaw
	m.scale = Vector3(s, s, s)
	add_child(m)
	return m


## Бетонные блоки поперёк трассы и знак у съезда.
func _junction() -> void:
	var s := main_s(TURN_Z - 26.0)
	var p := main.pos(s)
	var d := main.dir(s)
	var r := Vector3(-d.z, 0, d.x)
	var a := atan2(-d.x, -d.z)
	for i in 4:
		_place("concrete_road_barrier", p + r * (-4.4 + i * 2.95) + d * (0.35 if i % 2 else 0.0), a + (0.07 if i % 2 else -0.05))
	_place("old_tyre", p + r * 0.6 - d * 1.6, a, 1.2)
	sign_node = Node3D.new()
	var bs := 40.0
	var bp := branch.pos(bs)
	var bd := branch.dir(bs)
	var br := Vector3(-bd.z, 0, bd.x)
	var sp := bp + br * 3.0
	sign_node.position = Vector3(sp.x, height(sp.x, sp.z), sp.z)
	sign_node.rotation.y = atan2(-bd.x, -bd.z) + 0.16
	add_child(sign_node)
	var k := MeshKit.new()
	var wood := Mats.pbr("weathered_planks", 0.9, Color(0.5, 0.46, 0.42), 0.3)
	k.box(wood, Vector3(-0.62, 0.95, -0.05), Vector3(0.09, 2.3, 0.09), Basis(Vector3.BACK, 0.03), false)
	k.box(wood, Vector3(0.62, 0.95, -0.05), Vector3(0.09, 2.2, 0.09), Basis(Vector3.BACK, -0.02), false)
	var plate := StandardMaterial3D.new()
	plate.albedo_texture = Mats.tex("res://assets/decals/sign_diff.jpg")
	var arm := Mats.tex("res://assets/decals/sign_arm.jpg")
	plate.roughness_texture = arm
	plate.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	plate.metallic_texture = arm
	plate.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	plate.metallic = 0.5
	k.box(Mats.flat(Color(0.12, 0.09, 0.07), 0.7, 0.4), Vector3(0, 1.62, 0.0), Vector3(1.5, 1.12, 0.02), Basis(), false)
	k.decal(plate, Vector3(0, 1.62, 0.013), Vector2(1.5, 1.125), Vector3.BACK)
	k.commit(sign_node)


func _process(_dt: float) -> void:
	if is_instance_valid(focus):
		RenderingServer.global_shader_parameter_set("viewer_pos", focus.global_position)
		scatter.track(focus.global_position)
