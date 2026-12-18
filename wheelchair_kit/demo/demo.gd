extends Node3D
## Комната для пробы коляски: пол в клетку 1 × 1 м, стены, пандус 1:12 на площадку 0,5 м, порог 2 см, узкий
## проём 0,9 м, колонны и ящики, тёмный коридор под крышей — для фонаря. Всё собирается кодом.
## Коляска — wheelchair/wheelchair.tscn (её можно поставить в любую свою сцену так же).

const Chair := preload("res://wheelchair/wheelchair.tscn")

var chair: CharacterBody3D
var _hud: Label
var _speed := "3 из 5"


func _ready() -> void:
	_build_world()
	chair = Chair.instantiate()
	add_child(chair)
	chair.global_position = Vector3(0, 0.02, 4.0)
	chair.speed_changed.connect(func(level: int, count: int):
		_speed = "%d из %d" % [level + 1, count]
		_update_hud())
	_build_hud()


func _process(_dt: float) -> void:
	_update_hud()


func _update_hud() -> void:
	if _hud == null or chair == null:
		return
	_hud.text = "W/S, стрелки — вперёд / назад     A/D — поворот     мышь — смотреть\n" \
		+ "R / Q, колесо мыши — скорость: %s (%.1f км/ч)\n" % [_speed, absf(chair.v) * 3.6] \
		+ "F — фонарь     H — сигнал     V — вид со стороны (%s)     Esc — отпустить мышь" % ("вкл" if chair.third_person else "выкл")


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud = Label.new()
	_hud.position = Vector2(16, 12)
	_hud.add_theme_font_size_override("font_size", 17)
	_hud.add_theme_color_override("font_color", Color(1, 1, 1, 0.92))
	_hud.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_hud.add_theme_constant_override("outline_size", 5)
	layer.add_child(_hud)


# ------------------------------------------------------------------------------ комната
func _build_world() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.36, 0.5, 0.68)
	sm.sky_horizon_color = Color(0.7, 0.72, 0.74)
	sm.ground_horizon_color = Color(0.5, 0.48, 0.45)
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.ssao_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-52), deg_to_rad(-35), 0)
	sun.light_energy = 1.4
	sun.shadow_enabled = true
	add_child(sun)
	var floor_m := StandardMaterial3D.new()
	floor_m.albedo_texture = _checker()
	floor_m.uv1_scale = Vector3.ONE * 0.5  # трипланар: клетка 1 м
	floor_m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	floor_m.uv1_triplanar = true
	floor_m.roughness = 0.8
	var wall_m := _mat(Color(0.78, 0.76, 0.7))
	var dark_m := _mat(Color(0.35, 0.33, 0.3))
	var wood_m := _mat(Color(0.45, 0.3, 0.18))
	_block(Vector3(0, -0.05, 0), Vector3(30, 0.1, 30), floor_m)
	# стены вокруг
	for s in [-1.0, 1.0]:
		_block(Vector3(15.1 * s, 1.4, 0), Vector3(0.2, 2.8, 30.4), wall_m)
		_block(Vector3(0, 1.4, 15.1 * s), Vector3(30.4, 2.8, 0.2), wall_m)
	# пандус 1:12 (6 м на 0,5 м) и площадка с бортиками
	var ramp := _block(Vector3(-8.0, 0.0, 0.0), Vector3(1.4, 0.1, 6.02), wall_m)
	ramp.rotation.x = atan2(0.5, 6.0)
	ramp.position = Vector3(-8.0, 0.25 - 0.05, 0.0)
	_block(Vector3(-8.0, 0.2, -5.0), Vector3(1.4, 0.6, 4.0), wall_m)
	for s in [-1.0, 1.0]:
		_block(Vector3(-8.0 + 0.75 * s, 0.75, -5.0), Vector3(0.06, 0.5, 4.0), dark_m)
	# порог 2 см и узкий проём 0,9 м в стенке
	_block(Vector3(5.0, 0.01, 2.0), Vector3(1.2, 0.02, 0.12), wood_m)
	_block(Vector3(5.0 - 1.45, 1.1, -1.0), Vector3(2.0, 2.2, 0.15), wall_m)
	_block(Vector3(5.0 + 1.45, 1.1, -1.0), Vector3(2.0, 2.2, 0.15), wall_m)
	_block(Vector3(5.0, 2.05, -1.0), Vector3(0.9, 0.3, 0.15), wall_m)
	# колонны и ящики
	for p in [Vector3(-3, 0, -4), Vector3(2, 0, -6), Vector3(-1, 0, -9)]:
		_column(p, 0.25, 2.8, dark_m)
	for p in [Vector3(3.5, 0.3, 6.5), Vector3(-4.5, 0.3, 7.0), Vector3(9.0, 0.3, 4.0)]:
		_block(p, Vector3(0.8, 0.6, 0.6), wood_m)
	# тёмный коридор под крышей (2 м шириной, 10 м длиной) — попробовать фонарь
	var cx := 11.0
	for s in [-1.0, 1.0]:
		_block(Vector3(cx + 1.1 * s, 1.4, -8.0), Vector3(0.2, 2.8, 10.0), dark_m)
	_block(Vector3(cx, 2.85, -8.0), Vector3(2.4, 0.1, 10.0), dark_m)
	_block(Vector3(cx, 1.4, -13.1), Vector3(2.4, 2.8, 0.2), dark_m)
	for z in [-5.0, -8.0, -11.0]:
		_block(Vector3(cx - 0.75, 0.3, z), Vector3(0.4, 0.6, 0.4), wood_m)


func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.85
	return m


func _checker() -> ImageTexture:
	var img := Image.create(256, 256, true, Image.FORMAT_RGB8)
	for y in 256:
		for x in 256:
			var a: bool = (x / 128 + y / 128) % 2 == 0
			var c := Color(0.62, 0.6, 0.56) if a else Color(0.5, 0.48, 0.45)
			if x % 128 < 2 or y % 128 < 2:
				c = c.darkened(0.25)
			img.set_pixel(x, y, c)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _block(center: Vector3, size: Vector3, m: Material) -> StaticBody3D:
	var body := StaticBody3D.new()
	add_child(body)
	body.position = center
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	body.add_child(mi)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	return body


func _column(foot: Vector3, r: float, h: float, m: Material) -> void:
	var body := StaticBody3D.new()
	add_child(body)
	body.position = foot + Vector3(0, h * 0.5, 0)
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	mi.mesh = cm
	mi.material_override = m
	body.add_child(mi)
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = r
	shape.height = h
	cs.shape = shape
	body.add_child(cs)
