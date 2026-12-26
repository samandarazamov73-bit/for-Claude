class_name Flora
extends RefCounted
## Подготовка леса: породы, LOD, материалы и «сеялка», общая для лагерной карты и для дороги.

const TREES := "res://assets/forest/trees.glb"
## порода: [доля, радиус ствола, колонка импостора (-1 нет), высота импостора]
const SPECIES := {
	"fir_a": [0.30, 0.24, 0, 18.96], "fir_b": [0.22, 0.2, 1, 14.08], "pine_a": [0.18, 0.26, 2, 20.4], "pine_b": [0.14, 0.24, 3, 17.55],
	"bare_a": [0.07, 0.2, -1, 0.0], "fir_young": [0.09, 0.07, -1, 0.0],
}


## Дерево с готовыми материалами коры и хвои; near/far — границы видимости этого уровня детализации.
static func dressed(sp: String, lod: int, near: float, far: float) -> ArrayMesh:
	var needles := "res://assets/forest/conifer_atlas.png"
	var under := "res://assets/forest/undergrowth_atlas.png"
	var m: ArrayMesh = Mats.mesh(TREES, "%s_lod%d" % [sp, lod]).duplicate()
	for s in m.get_surface_count():
		var mn := String(m.surface_get_material(s).resource_name) if m.surface_get_material(s) else ""
		if mn == "bark":
			m.surface_set_material(s, Mats.shader("bark", {"albedo_tex": Mats.map("pine_bark", "diff"), "normal_tex": Mats.map("pine_bark", "nor"), "arm_tex": Mats.map("pine_bark", "arm"), "near_cut": near, "far_cut": far, "tint": Color(0.62, 0.6, 0.6) if sp == "bare_a" else Color(0.82, 0.78, 0.74)}))
		else:
			var dead := mn == "deadwood"
			m.surface_set_material(s, Mats.shader("foliage", {"albedo_tex": Mats.tex(under if dead else needles), "near_fade": near, "far_fade": far + 1.5, "fade_width": 4.0, "tint": Color(0.85, 0.8, 0.74) if dead else Color(0.74, 0.86, 0.76), "cutoff": 0.36, "backlight": 0.2 if dead else 0.35}))
	return m


## Регистрирует слои деревьев и подлеска. density масштабирует ёмкость.
static func setup(sc: Scatter, dense := 1.0) -> void:
	var k: float = Settings.p("lod")
	var d0 := 17.0 * k
	var d1 := 40.0 * k
	var view: float = Settings.p("view") + 20.0
	var under := "res://assets/forest/undergrowth_atlas.png"
	for sp: String in SPECIES:
		var has_imp: bool = SPECIES[sp][2] >= 0
		for lod in 2:
			var near := -1.0 if lod == 0 else d0
			var far := d0 if lod == 0 else (d1 if has_imp else d1 * 1.35)
			var m := dressed(sp, lod, near, far)
			sc.add_layer("%s_%d" % [sp, lod], m, near, far + 2.0, int((90 if lod == 0 else 340) * dense * maxf(0.8, k * k)), lod == 0)
	# дальние — плоские
	var q := QuadMesh.new()
	q.size = Vector2(0.5, 1.0)
	q.center_offset = Vector3(0, 0.5, 0)
	q.material = Mats.shader("impostor", {"atlas": Mats.tex("res://assets/forest/impostor_atlas.png"), "near_fade": d1 + 1.0, "fade_width": 6.0})
	sc.add_layer("impostor", q, d1 - 6.0, view, int(3400 * dense))
	# подлесок
	var g: float = Settings.p("grass")
	sc.add_layer("grass", _grass_mesh(under, 13.0 + 6.0 * g), 0.0, 13.0 + 6.0 * g, int(9000 * g * dense))
	for i in 4:
		sc.add_layer("fern_%d" % i, _wrap("fern_02", "fern_02_%d" % i, 24.0, Color(0.72, 0.84, 0.66)), 0.0, 24.0, 180)
	for i in 4:
		sc.add_layer("shrub_%d" % i, _wrap("shrub_03", "shrub_03_%d" % i, 30.0, Color(0.6, 0.62, 0.5)), 0.0, 30.0, 110)
	for i in 6:
		sc.add_layer("rock_%d" % i, _wrap("rock_moss_set_01", "rock_moss_set_01_%d" % i, 34.0, Color.WHITE, false), 0.0, 34.0, 60)
	for i in 3:
		sc.add_layer("twigs_%d" % i, _wrap("dry_branches_medium_01", "dry_branches_medium_01_%d" % i, 18.0, Color(0.8, 0.76, 0.72)), 0.0, 18.0, 110)
	sc.add_layer("stump", _wrap("tree_stump_01", "", 34.0, Color.WHITE, false), 0.0, 34.0, 30)
	sc.add_layer("log", _wrap("dead_tree_trunk", "", 40.0, Color.WHITE, false), 0.0, 40.0, 30)


## Берёт материал glTF и переносит его карты в наш шейдер с плавным исчезновением.
static func _wrap(prop: String, node: String, far: float, tint: Color, sway := true) -> Mesh:
	var m: ArrayMesh = Mats.prop_mesh(prop, node).duplicate()
	for s in m.get_surface_count():
		var o := m.surface_get_material(s) as BaseMaterial3D
		if o == null:
			continue
		if sway:
			m.surface_set_material(s, Mats.shader("foliage", {"albedo_tex": o.albedo_texture, "far_fade": far, "fade_width": 4.0, "tint": tint, "plain_color": true, "sway": 0.0, "cutoff": 0.4, "backlight": 0.3}))
		else:
			var c: BaseMaterial3D = o.duplicate()
			c.albedo_color = tint.darkened(0.25)
			c.roughness = 0.75
			c.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_OBJECT_DITHER if not Settings.is_compat() else BaseMaterial3D.DISTANCE_FADE_DISABLED
			c.distance_fade_min_distance = far
			c.distance_fade_max_distance = far - 4.0
			m.surface_set_material(s, c)
	return m


## Кустик травы: три скрещённые карточки из атласа.
static func _grass_mesh(atlas: String, far: float) -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 3:
		var a := PI / 3.0 * i + 0.3
		var r := Vector3(cos(a), 0, sin(a)) * 0.34
		var u0 := 0.75 if i == 1 else 0.5
		var v0 := 0.5 if i == 2 else 0.0
		var lean := Vector3(sin(a), 0, -cos(a)) * 0.07
		var p := [-r, r, r + Vector3(0, 0.46, 0) + lean, -r + Vector3(0, 0.46, 0) + lean]
		var uv := [Vector2(u0, v0 + 0.497), Vector2(u0 + 0.25, v0 + 0.497), Vector2(u0 + 0.25, v0 + 0.004), Vector2(u0, v0 + 0.004)]
		for j: int in [0, 1, 2, 0, 2, 3]:
			st.set_normal(Vector3(0, 1, 0) + lean)
			st.set_color(Color(0.0 if j < 2 else 0.8, 0.45 if j < 2 else 1.0, 0.5, 1))
			st.set_uv(uv[j])
			st.add_vertex(p[j])
	st.set_material(Mats.shader("foliage", {"albedo_tex": Mats.tex(atlas), "far_fade": far, "fade_width": 6.0, "tint": Color(1.0, 1.0, 0.8), "cutoff": 0.38, "sway": 0.8, "backlight": 0.5}))
	return st.commit()


static func pick(r: RandomNumberGenerator) -> String:
	var v := r.randf()
	for sp: String in SPECIES:
		v -= SPECIES[sp][0]
		if v <= 0.0:
			return sp
	return "fir_a"


## Ставит дерево во все LOD-слои. Возвращает радиус ствола.
static func tree(sc: Scatter, sp: String, pos: Vector3, r: RandomNumberGenerator, scale := 1.0) -> float:
	var s := scale * r.randf_range(0.82, 1.18)
	var c := Color(r.randf(), r.randf(), 0, 0)
	var b := Basis(Vector3.UP, r.randf() * TAU).rotated(Vector3(1, 0, 0), r.randfn(0.0, 0.018)).scaled(Vector3(s, s * r.randf_range(0.92, 1.1), s))
	var x := Transform3D(b, pos)
	sc.put(sp + "_0", x, c)
	sc.put(sp + "_1", x, c)
	var i: int = SPECIES[sp][2]
	if i >= 0:
		var h: float = SPECIES[sp][3] * s
		sc.put("impostor", Transform3D(Basis.from_scale(Vector3(h, h, h)), pos), Color(c.r, c.g, i * 0.25, 0))
	return SPECIES[sp][1] * s


static func scatter_under(sc: Scatter, pos: Vector3, r: RandomNumberGenerator, wild: float) -> void:
	var yaw := r.randf() * TAU
	var c := Color(r.randf(), r.randf(), 0, 0)
	var v := r.randf()
	if v < 0.80:
		for k in 2:
			var q := pos + Vector3(r.randf_range(-0.7, 0.7), 0, r.randf_range(-0.7, 0.7))
			var u := r.randf_range(0.6, 1.2)
			sc.put("grass", Transform3D(Basis(Vector3.UP, yaw + 1.0 + k).scaled(Vector3(u, u, u)), q), c)
		var s := r.randf_range(0.55, 1.35)
		sc.put("grass", Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(s, s * r.randf_range(0.7, 1.2), s)), pos), c)
	elif v < 0.80 + 0.10 * wild:
		var s := r.randf_range(0.7, 1.25)
		sc.put("fern_%d" % r.randi_range(0, 3), Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(s, s, s)), pos), c)
	elif v < 0.80 + 0.135 * wild:
		var s := r.randf_range(2.0, 3.6)
		sc.put("shrub_%d" % r.randi_range(0, 3), Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(s, s, s)), pos), c)
	elif v < 0.955:
		var s := r.randf_range(0.7, 1.2)
		sc.put("twigs_%d" % r.randi_range(0, 2), Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(s, s, s)), pos), c)
	elif v < 0.985:
		var s := r.randf_range(0.35, 1.0)
		sc.put("rock_%d" % r.randi_range(0, 5), Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(s, s, s)), pos - Vector3(0, 0.06, 0)), c)
	elif v < 0.993:
		sc.put("stump", Transform3D(Basis(Vector3.UP, yaw), pos), c)
	else:
		sc.put("log", Transform3D(Basis(Vector3.UP, yaw), pos), c)
