extends Node3D
## Sanatorium: first-person electric wheelchair in a half-abandoned Soviet sanatorium.
## Loads the building (assets/sanatorium.glb, exported by tools/blender/build_sanatorium.py) and the
## level description (assets/level.json), then builds collisions, occluders, doors, lamps and switches,
## the elevator, rats and cockroaches, sound and the player.

const Wheelchair = preload("res://sanatorium/scripts/wheelchair.gd")
const DoorGroup = preload("res://sanatorium/scripts/door_group.gd")
const LightManager = preload("res://sanatorium/scripts/lights.gd")
const Lift = preload("res://sanatorium/scripts/lift.gd")
const Critters = preload("res://sanatorium/scripts/critters.gd")
const Ambience = preload("res://sanatorium/scripts/ambience.gd")
const Hud = preload("res://sanatorium/scripts/hud.gd")
const Switch = preload("res://sanatorium/scripts/switch.gd")
const Quality = preload("res://sanatorium/scripts/quality.gd")
const GrimeDecals = preload("res://sanatorium/scripts/grime_decals.gd")
const Decor = preload("res://sanatorium/scripts/decor.gd")

const L_WORLD := 1
const L_PLAYER := 2
const L_DOORS := 4
const L_INTERACT := 8
const L_LIFT := 16

const COLLIDE_PREFIX := ["Shell_", "Pilasters_", "WindowReveals_", "WindowSills_", "OpeningLinings", "InteriorGlazing",
	"Stair1_Flights", "Stair2_Flights", "Stair3_Flights", "Lift_Landing", "Lift_Machine", "DoorFrame_"]

var level: Dictionary
var building: Node3D
var nodes := {}
var rooms := {}
var room_list := []
var player: CharacterBody3D
var hud: CanvasLayer
var lights: Node3D
var lift: Node3D
var critters: Node3D
var ambience: Node3D
var quality: Node
var grime: Node3D                      # наклейки грязи (grime_decals.gd)
var env: Environment
var moon: DirectionalLight3D
var sky_mat: ProceduralSkyMaterial
var cam_attr: CameraAttributesPractical
var door_groups := []
var rng := RandomNumberGenerator.new()
var stats := {}


func _ready() -> void:
	rng.seed = 1975
	_setup_input()
	_fit_window_macos()
	_setup_audio_buses()
	level = JSON.parse_string(FileAccess.get_file_as_string("res://sanatorium/assets/level.json"))
	var t0 := Time.get_ticks_msec()
	building = (load("res://sanatorium/assets/sanatorium.glb") as PackedScene).instantiate()
	add_child(building)
	_index(building)
	stats["coplanar_fixed"] = fix_coplanar(building)
	for r in level["rooms"]:
		rooms[r["id"]] = r
		room_list.append(r)
	_setup_environment()
	_tune_materials()
	_build_static_colliders()
	stats["stair_closets"] = close_stair_closets()      # под вторым маршем на 1-м этаже — стенка кладовки
	_build_occluders_and_ranges()
	stats["models_swapped"] = swap_models(building)     # свои 3D-модели из sanatorium/models/
	stats["upholstered"] = upholster()                  # бежевые диваны — в ткани, а не «фанерные ящики»
	stats["grounded"] = ground_furniture()              # ширмы, тележки… — на пол, а не в 10 см над ним
	stats["models_on_tables"] = dress_tables(building)  # термос, кружка, хлеб на столах; мониторы на столиках
	stats["reseated"] = reseat_items(building)          # чемоданы, книги, радио… — на верх своей мебели
	stats["settled"] = settle_items()                   # и без щели: ровно на самую высокую точку опоры под ними
	stats["separated"] = separate_furniture()           # кресла и стулья не въезжают в столики рядом
	stats["lamps_swapped"] = swap_fixtures()            # свои лампы-трубки и абажуры на месте старых
	stats["decor"] = Decor.apply(building, model_type, has_model)   # свои картины, циферблаты, экраны, таблички
	_build_furniture_colliders()
	_build_blockers()
	hud = Hud.new()
	hud.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(hud)
	player = Wheelchair.new()
	player.game = self
	add_child(player)
	var sp: Dictionary = level["spawn"]
	player.global_position = _v3(sp["pos"]) + Vector3(0, 0.05, 0)
	player.rotation.y = float(sp["yaw"])
	player.reset_physics_interpolation()
	_build_doors()
	_build_thresholds()
	lights = LightManager.new()
	add_child(lights)
	lights.setup(self)
	_build_switches()
	lift = Lift.new()
	add_child(lift)
	lift.setup(self)
	_assign_storey_layers()
	grime = GrimeDecals.new()
	grime.name = "GrimeDecals"
	add_child(grime)
	grime.place.call_deferred(self)                     # протечки, облупленная краска, трещины, затёртости
	critters = Critters.new()
	critters.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF   # they move in _process
	add_child(critters)
	critters.setup(self)
	ambience = Ambience.new()
	add_child(ambience)
	ambience.setup(self)
	quality = Quality.new()
	add_child(quality)
	quality.setup(self)
	stats["load_ms"] = Time.get_ticks_msec() - t0
	print("Sanatorium loaded in %d ms: %s" % [stats["load_ms"], str(stats)])
	if not shrunk.is_empty():
		print("SHRUNK ", shrunk)
	var args := OS.get_cmdline_user_args()
	if "--test" in args or "--shots" in args or "--bench" in args:
		var tr: Node = load("res://sanatorium/tests/test_runner.gd").new()
		tr.game = self
		add_child(tr)
	elif has_node("Director"):
		get_node("Director").begin(self)        # сюжет «The Last Shake» (story/director.gd)
	else:
		hud.show_intro()


# ------------------------------------------------------------------------------ helpers
func _v3(a) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


func _index(n: Node) -> void:
	nodes[String(n.name)] = n
	for c in n.get_children():
		_index(c)


func node(name: String) -> Node:
	return nodes.get(name)


## Room containing world point p (the smallest one when spaces overlap in height).
func room_at(p: Vector3) -> Dictionary:
	var best := {}
	for r in room_list:
		if p.y < float(r["floor_y"]) - 0.3 or p.y > float(r["ceil_y"]) + 0.1:
			continue
		for q in r["rects"]:
			if p.x >= q[0] and p.x <= q[1] and p.z >= q[2] and p.z <= q[3]:
				if best.is_empty() or (float(r["ceil_y"]) - float(r["floor_y"])) < (float(best["ceil_y"]) - float(best["floor_y"])):
					best = r
	return best


func play_at(stream_name: String, pos: Vector3, vol_db := 0.0, pitch := 1.0, max_dist := 25.0) -> void:
	var p := AudioStreamPlayer3D.new()
	p.stream = sfx(stream_name)
	p.volume_db = vol_db
	p.pitch_scale = pitch
	p.max_distance = max_dist
	p.unit_size = 3.0
	p.bus = "World"
	add_child(p)
	p.global_position = pos
	p.finished.connect(p.queue_free)
	p.play()


var _sfx_cache := {}


## Звук здания. Есть варианты (name_2.wav, name_3.wav …) — каждый раз случайный (петли — всегда основной).
func sfx(name: String, loop := false) -> AudioStream:
	if not loop:
		var vs: Array = sfx_variants("res://sanatorium/assets/sfx/", name, _sfx_cache)
		if vs.size() > 1:
			return vs[randi() % vs.size()]
	var key := name + ("#l" if loop else "")
	if _sfx_cache.has(key):
		return _sfx_cache[key]
	var s: AudioStreamWAV = load("res://sanatorium/assets/sfx/%s.wav" % name)
	if loop:
		s = s.duplicate()
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = int(s.get_length() * s.mix_rate)
	_sfx_cache[key] = s
	return s


static func sfx_variants(dir: String, name: String, cache: Dictionary) -> Array:
	var key := "#v" + dir + name
	if cache.has(key):
		return cache[key]
	var out: Array = []
	for k in range(1, 7):
		var p: String = dir + name + ("" if k == 1 else "_%d" % k) + ".wav"
		if ResourceLoader.exists(p):
			out.append(load(p))
	cache[key] = out
	return out


# ------------------------------------------------------------------------------ setup
func _setup_input() -> void:
	var keys := {
		"drive_forward": [KEY_W, KEY_UP], "drive_back": [KEY_S, KEY_DOWN], "turn_left": [KEY_A, KEY_LEFT],
		"turn_right": [KEY_D, KEY_RIGHT], "interact": [KEY_E], "flashlight": [KEY_F], "horn": [KEY_H],
		"speed_up": [KEY_EQUAL, KEY_KP_ADD, KEY_R], "speed_down": [KEY_MINUS, KEY_KP_SUBTRACT, KEY_Q],
		"pause": [KEY_ESCAPE], "fullscreen": [KEY_F11], "quality": [KEY_G, KEY_F2], "fps_limit": [KEY_L], "debug_info": [KEY_F3],
	}
	for a in keys:
		if not InputMap.has_action(a):
			InputMap.add_action(a, 0.2)
		for k in keys[a]:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event(a, ev)
	# Mac: Ctrl+Cmd+F is the system full-screen shortcut (F11 there shows the desktop)
	var mac_fs := InputEventKey.new()
	mac_fs.physical_keycode = KEY_F
	mac_fs.ctrl_pressed = true
	mac_fs.meta_pressed = true
	InputMap.action_add_event("fullscreen", mac_fs)
	var joy := {"interact": JOY_BUTTON_A, "flashlight": JOY_BUTTON_X, "horn": JOY_BUTTON_Y, "speed_up": JOY_BUTTON_RIGHT_SHOULDER,
		"speed_down": JOY_BUTTON_LEFT_SHOULDER, "pause": JOY_BUTTON_START}
	for a in joy:
		var jb := InputEventJoypadButton.new()
		jb.button_index = joy[a]
		InputMap.action_add_event(a, jb)
	for pair in [["drive_forward", JOY_AXIS_LEFT_Y, -1.0], ["drive_back", JOY_AXIS_LEFT_Y, 1.0],
			["turn_left", JOY_AXIS_LEFT_X, -1.0], ["turn_right", JOY_AXIS_LEFT_X, 1.0]]:
		var jm := InputEventJoypadMotion.new()
		jm.axis = pair[1]
		jm.axis_value = pair[2]
		InputMap.action_add_event(pair[0], jm)
	var wheel_up := InputEventMouseButton.new()
	wheel_up.button_index = MOUSE_BUTTON_WHEEL_UP
	InputMap.action_add_event("speed_up", wheel_up)
	var wheel_dn := InputEventMouseButton.new()
	wheel_dn.button_index = MOUSE_BUTTON_WHEEL_DOWN
	InputMap.action_add_event("speed_down", wheel_dn)
	# ЛКМ — удар («The Last Shake»): действие «attack» задаёт GameState


func _setup_audio_buses() -> void:
	# фон внутри здания (гул, низкий дрон, гомон утренней больницы) — на своей шине, на 5 дБ тише остального
	if AudioServer.get_bus_index("Background") < 0:
		AudioServer.add_bus()
		var b := AudioServer.bus_count - 1
		AudioServer.set_bus_name(b, "Background")
		AudioServer.set_bus_send(b, "Master")
		AudioServer.set_bus_volume_db(b, -5.0)
	if AudioServer.get_bus_index("World") >= 0:
		return
	AudioServer.add_bus()
	var i := AudioServer.bus_count - 1
	AudioServer.set_bus_name(i, "World")
	AudioServer.set_bus_send(i, "Master")
	var rv := AudioEffectReverb.new()
	rv.room_size = 0.55
	rv.damping = 0.45
	rv.wet = 0.22
	rv.dry = 0.9
	rv.predelay_msec = 28.0
	AudioServer.add_bus_effect(i, rv)


func _setup_environment() -> void:
	env = Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sky_mat = sm
	# ночное небо за окнами: лунный свет примерно в тысячу раз слабее света ламп — окна изнутри почти чёрные
	sm.sky_top_color = Color(0.006, 0.01, 0.022)
	sm.sky_horizon_color = Color(0.018, 0.022, 0.036)
	sm.ground_bottom_color = Color(0.004, 0.004, 0.005)
	sm.ground_horizon_color = Color(0.014, 0.015, 0.02)
	sm.sun_angle_max = 1.0
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	# реалистично: ночь, свет только от ламп; почти нейтральный слабый рассеянный свет, без зелени
	# слабый ровный рассеянный свет — только чтобы тени не были мёртво-чёрными; остальное даёт отражённый
	# свет SSIL (стены подсвечивают друг друга от ламп), как в настоящем помещении
	env.ambient_light_color = Color(0.36, 0.37, 0.4)
	env.ambient_light_energy = 0.04
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.tonemap_agx_white = 8.0                 # фотореализм: белая точка ниже стандартной 16,3 — светлее полутона
	env.tonemap_agx_contrast = 1.3
	env.ssao_enabled = true
	env.ssao_radius = 0.9
	env.ssao_intensity = 1.6
	env.ssao_power = 1.6
	env.ssao_detail = 0.6
	env.ssil_enabled = true
	env.ssil_radius = 5.0
	env.ssil_intensity = 1.5
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_bloom = 0.02
	env.glow_hdr_threshold = 1.4
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.007          # лёгкая пыльная дымка у ламп, без молочной пелены
	env.volumetric_fog_albedo = Color(0.8, 0.8, 0.78)
	env.volumetric_fog_anisotropy = 0.25
	env.volumetric_fog_emission = Color(0, 0, 0)
	env.volumetric_fog_length = 40.0
	env.volumetric_fog_ambient_inject = 0.0
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.95
	env.adjustment_contrast = 1.06
	# цветокоррекция как у плёнки: тени чуть холоднее, света чуть теплее — без зелёного «фильтра»
	var grade := Gradient.new()
	grade.set_color(0, Color(0.0, 0.004, 0.012))
	grade.set_color(1, Color(1.0, 0.985, 0.95))
	grade.add_point(0.5, Color(0.5, 0.5, 0.49))
	var lut := GradientTexture1D.new()
	lut.gradient = grade
	lut.width = 256
	env.adjustment_color_correction = lut
	var we := WorldEnvironment.new()
	we.environment = env
	# адаптация глаза: из тёмного коридора в светлую комнату картинка сначала ярче, потом привыкает;
	# в темноте глаз «открывается», но немного (страшно должно оставаться темно)
	cam_attr = CameraAttributesPractical.new()
	cam_attr.auto_exposure_enabled = true
	cam_attr.auto_exposure_scale = 0.27
	cam_attr.auto_exposure_speed = 0.6
	cam_attr.auto_exposure_min_sensitivity = 60.0
	cam_attr.auto_exposure_max_sensitivity = 120.0
	we.camera_attributes = cam_attr
	add_child(we)
	moon = DirectionalLight3D.new()
	moon.light_color = Color(0.5, 0.58, 0.8)
	moon.light_energy = 0.07
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 40.0
	moon.light_volumetric_fog_energy = 0.4
	moon.rotation_degrees = Vector3(-32, -150, 0)
	add_child(moon)


## Утро (глава 6, настоящая больница): низкое солнце (~3500 K, «золотой час») светит в окна и рисует на полу
## их пятна, небо голубое; рассеянный свет — холодный, от неба; глаз настроен на дневной свет — лампы
## накаливания рядом с окнами выглядят тёплыми (lights.hospital_day). Дымка в лучах из окон — объёмный туман.
## Утро как на настоящей фотографии палаты: главный свет — из окон (мягкий свет неба, тени под кроватями),
## заполняющего света немного — от него стены не плоские; цвета полные, без дымки и свечения; за стёклами
## виден лес (панорама снята в прологе: tests/shots.gd --case=panorama → tools/user_assets/make_window_panorama.py),
## окна светлее комнаты, но не белые пятна. Ночные эффекты плёнки днём почти убраны (hud.set_day).
const MORNING_PANORAMA := "res://sanatorium/assets/morning_panorama.jpg"
const MORNING_SKY_SHADER := """
shader_type sky;
uniform sampler2D pano : source_color, filter_linear, repeat_enable;
uniform float energy = 1.0;        // свет улицы, который входит в окна (освещение и отражения)
uniform float view_energy = 1.0;   // как улица видна в окне: ярче стен, но не белое пятно (как на фото)
uniform float squeeze = 1.0;       // > 1 — лес ниже над горизонтом, будто дальше от здания
uniform float haze = 0.0;          // воздушная дымка у горизонта: дальний лес светлее и голубее
uniform vec3 haze_color = vec3(0.8, 0.84, 0.88);
void sky() {
	vec3 d = normalize(EYEDIR);
	float el = asin(clamp(d.y, -1.0, 1.0));
	vec2 uv = vec2(atan(d.x, -d.z) / (2.0 * PI), clamp(0.5 - el * squeeze / PI, 0.0, 1.0));
	vec3 c = textureLod(pano, vec2(fract(uv.x), uv.y), 0.0).rgb;
	c = mix(c, haze_color, haze * exp(-abs(el) * 6.0));
	COLOR = c * (AT_CUBEMAP_PASS ? energy : view_energy);
}
"""
## Подобрано по кадрам tests/shots.gd --case=lightlab рядом с фотографией настоящей палаты (утро, свет из окон):
## gi — глобальное освещение SDFGI (свет улицы входит только через окна и отражается от пола и стен; тени под
## мебелью и у окон — сами), bounce — сколько света переотражается; sky — сила света улицы для освещения,
## view — как ярко улица видна в окне (ярче стен, но лес различим); exp — экспозиция (больше — светлее);
## amb — ровный рассеянный свет; win — мягкий свет окон на пол (aim — насколько вниз, cone — ширина пучка,
## att — мягкость края); sun — солнце; curt — свет сквозь шторы; floor — пол без оранжевого оттенка;
## sat — насыщенность, agx_c — контраст тональной кривой.
## wb — нейтральный баланс белого (убирает желтизну от тёплого пола и штор), squeeze/haze — лес за окном
## ниже и дальше (см. MORNING_SKY_SHADER).
const DAY_LOOK := {"amb": 0.13, "win": 0.35, "sun": 0.9, "sky": 30.0, "view": 3.2, "agx_c": 1.35, "ssil": 0.8,
	"exp": 0.26, "aim": 0.8, "cone": 89.0, "att": 2.0, "sat": 0.92, "curt": 0.45, "gi": 2.5, "bounce": 1.0, "floor": 1.0,
	"wb": 1.0, "squeeze": 1.4, "haze": 0.03, "minsens": 28.0}
## Низкое качество (слабые машины): без глобального освещения — свет окон заметнее, рассеянного больше.
const DAY_LOOK_LOW := {"amb": 0.18, "win": 1.0, "sun": 0.9, "sky": 20.0, "view": 8.0, "agx_c": 1.35, "ssil": 0.0,
	"exp": 0.19, "aim": 0.8, "cone": 89.0, "att": 2.0, "sat": 0.92, "curt": 0.45, "gi": 0.0, "bounce": 0.0, "floor": 1.0,
	"wb": 1.0, "squeeze": 1.4, "haze": 0.03, "minsens": 20.0}


func day_look() -> Dictionary:
	return DAY_LOOK_LOW              # утро без SDFGI: почти та же картинка, а видеокарте в разы легче


var _floor_mats: Array = []          # полы: днём без оранжевого оттенка (под лампами накаливания он был к месту)
var _curtain_mats: Array = []
var is_day := false                  # quality.gd: днём дальний план не размывается
var _win_base: Array = []
var _pano_mat: ShaderMaterial
var _glass_mats: Array = []


func set_morning() -> void:
	if grime:
		grime.set_strength(0.6)                         # настоящая больница днём: грязь та же, но не так бросается
	if sky_mat:
		sky_mat.sky_top_color = Color(0.4, 0.55, 0.82)
		sky_mat.sky_horizon_color = Color(0.8, 0.85, 0.9)
		sky_mat.ground_horizon_color = Color(0.55, 0.56, 0.52)
		sky_mat.ground_bottom_color = Color(0.3, 0.3, 0.27)
		sky_mat.energy_multiplier = 1.0
	if ResourceLoader.exists(MORNING_PANORAMA):
		var sh := Shader.new()
		sh.code = MORNING_SKY_SHADER
		_pano_mat = ShaderMaterial.new()
		_pano_mat.shader = sh
		_pano_mat.set_shader_parameter("pano", load(MORNING_PANORAMA))
		env.sky.sky_material = _pano_mat
	env.ambient_light_color = Color(1.0, 0.98, 0.95)    # свет неба, отражённый кремовыми стенами
	env.ssao_intensity = 2.0                             # мягкие контактные тени под мебелью, как на фото
	env.volumetric_fog_density = 0.0                     # днём воздух чистый, без дымки
	env.adjustment_color_correction = null               # нейтральный баланс белого
	env.adjustment_contrast = 1.04
	env.adjustment_saturation = 1.0
	env.glow_enabled = false                             # без свечения вокруг окон — картинка чистая
	env.tonemap_agx_white = 8.0
	# стекло и тюль пропускают солнце: на полу — светлые пятна окон
	for n in building.find_children("*Glass*", "GeometryInstance3D", true, false) + \
			building.find_children("InteriorGlazing*", "GeometryInstance3D", true, false) + \
			building.find_children("Curtains*", "GeometryInstance3D", true, false):
		(n as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# шторы днём просвечивают: копия материала со свечением по их же текстуре (ночью шторы прежние)
	_curtain_mats.clear()
	for n in building.find_children("Curtains*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n
		for i in mi.mesh.get_surface_count():
			var cm = mi.get_active_material(i)
			if cm is BaseMaterial3D and not (cm as BaseMaterial3D).transparency in [BaseMaterial3D.TRANSPARENCY_DISABLED,
					BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR]:
				# тюль днём — тонкая прозрачная сетка: на солнце не белая пелена, сквозь неё виден лес
				var tm: BaseMaterial3D = cm.duplicate()
				tm.albedo_color.a *= 0.3
				mi.set_surface_override_material(i, tm)
				continue
			if cm is BaseMaterial3D:
				var dm: BaseMaterial3D = cm.duplicate()
				dm.emission_enabled = true
				dm.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
				dm.emission = Color(1.0, 0.9, 0.75)
				dm.emission_texture = dm.albedo_texture
				mi.set_surface_override_material(i, dm)
				_curtain_mats.append(dm)
	for m in _glass_mats:                                # чистое стекло днём почти не видно — за ним лес
		var gm: BaseMaterial3D = m
		gm.albedo_color.a = 0.05
		gm.albedo_texture = null                      # без разводов грязи: днём через окно ясно виден лес
		gm.roughness = 0.05
	moon.light_color = Color(1.0, 0.96, 0.9)
	moon.light_angular_distance = 3.0
	moon.light_volumetric_fog_energy = 0.0
	moon.shadow_enabled = true
	# утреннее солнце (~20° над горизонтом) со стороны палат 2-го этажа и чуть сбоку: лучи косо через окна
	var dir := Vector3(-0.5, -0.42, -1.0).normalized()
	moon.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP), Vector3.ZERO)
	is_day = true
	if cam_attr:
		cam_attr.dof_blur_far_enabled = false             # днём лес за окном резкий, как на фото
		cam_attr.auto_exposure_min_sensitivity = 20.0     # глаз привыкает к яркому дню: окна не выгорают
		cam_attr.auto_exposure_max_sensitivity = 110.0
	_daylight_windows(-dir)
	_win_base = []
	for l in _window_lights:
		_win_base.append(l.light_energy)
	if hud:
		hud.set_day(true)
	apply_day_look(day_look())


func apply_day_look(v: Dictionary) -> void:
	env.ambient_light_energy = float(v["amb"])
	env.tonemap_agx_contrast = float(v["agx_c"])
	env.ssil_intensity = float(v["ssil"])
	env.adjustment_saturation = float(v["sat"])
	moon.light_energy = float(v["sun"])
	if cam_attr:
		cam_attr.auto_exposure_scale = float(v["exp"])
		# нижний порог яркости для автоэкспозиции: выше — комната темнее (глаз не «вытягивает» её до белого)
		cam_attr.auto_exposure_min_sensitivity = float(v.get("minsens", 20.0))
	for i in mini(_window_lights.size(), _win_base.size()):
		var l: SpotLight3D = _window_lights[i]
		l.light_energy = float(_win_base[i]) * float(v["win"])
		l.spot_angle = float(v["cone"])
		l.spot_angle_attenuation = float(v["att"])     # больше — свет окна мягко сходит на нет к краям
		var inward: Vector3 = l.get_meta("in")
		l.global_transform.basis = Basis.looking_at((inward + Vector3(0, -float(v["aim"]), 0)).normalized(), Vector3.UP)
	if _pano_mat:
		_pano_mat.set_shader_parameter("energy", float(v["sky"]))
		_pano_mat.set_shader_parameter("view_energy", float(v["view"]) if float(v["view"]) > 0.0 else float(v["sky"]))
		_pano_mat.set_shader_parameter("squeeze", float(v["squeeze"]))
		_pano_mat.set_shader_parameter("haze", float(v["haze"]))
	# баланс белого — светом, как в жизни: wb > 0 — солнце, рассеянный свет и свечение штор нейтральнее
	# (таблица цвета после тональной кривой в Godot искажала полутона — тёмная пересыщенная картинка)
	var wb: float = clampf(float(v["wb"]), 0.0, 1.0)
	env.adjustment_color_correction = null
	env.ambient_light_color = Color(1.0, 0.98, 0.95).lerp(Color(0.93, 0.96, 1.0), wb)
	moon.light_color = Color(1.0, 0.96, 0.9).lerp(Color(1.0, 0.99, 0.97), wb)
	for m in _curtain_mats:
		(m as BaseMaterial3D).emission = Color(1.0, 0.9, 0.75).lerp(Color(1.0, 0.95, 0.88), wb)
	for m in _curtain_mats:
		(m as BaseMaterial3D).emission_energy_multiplier = float(v["curt"])
	for m in _floor_mats:
		var fm: BaseMaterial3D = m
		if not fm.has_meta("night_color"):
			fm.set_meta("night_color", fm.albedo_color)
		fm.albedo_color = (fm.get_meta("night_color") as Color) * Color(1, 1, 1).lerp(Color(0.84, 0.9, 0.98), float(v["floor"])) \
				* Color(1, 1, 1).lerp(Color(0.74, 0.87, 1.0), clampf(float(v["wb"]), 0.0, 1.0))   # линолеум бежевее, меньше рыжего отсвета
	# gi > 0 — настоящее глобальное освещение (SDFGI): свет неба и солнца входит только через окна,
	# отражается от пола и стен; тени под мебелью и у окон получаются сами, как в жизни
	var gi: float = float(v["gi"])
	if env.sdfgi_enabled != (gi > 0.0):
		env.sdfgi_enabled = gi > 0.0
	# отражения неба: с SDFGI они закрыты стенами; без него небо отражалось бы в коже и лаке прямо сквозь
	# стены — мебель серела. Тогда отражения только от экрана (SSR) и от света ламп.
	env.reflected_light_source = Environment.REFLECTION_SOURCE_BG if gi > 0.0 else Environment.REFLECTION_SOURCE_DISABLED
	# задаём только то, что поменялось: любая смена сетки SDFGI сбрасывает накопленный свет
	# небо в глобальное освещение не берём: оно просачивалось под пол и снизу высвечивало всё, что стоит на полу
	# (низ кресел, диванов, горшков, люди — белёсые). Свет неба в комнату и так дают окна (их прожекторы) и
	# рассеянный свет; палата выглядит так же, а вещи — своего цвета.
	if env.sdfgi_read_sky_light:
		env.sdfgi_read_sky_light = false
	if gi > 0.0 and (env.sdfgi_cascades != 4 or not is_equal_approx(env.sdfgi_min_cell_size, 0.15)):
		env.sdfgi_use_occlusion = true
		env.sdfgi_cascades = 4
		env.sdfgi_min_cell_size = 0.15
		env.sdfgi_y_scale = Environment.SDFGI_Y_SCALE_75_PERCENT
		env.sdfgi_normal_bias = 1.1
		env.sdfgi_probe_bias = 1.1
	if gi > 0.0:
		if not is_equal_approx(env.sdfgi_energy, gi):
			env.sdfgi_energy = gi
		if not is_equal_approx(env.sdfgi_bounce_feedback, float(v["bounce"])):
			env.sdfgi_bounce_feedback = float(v["bounce"])


## Дневной свет из окон. Окна находим по подоконникам (WindowSills_*): каждый подоконник — своя группа
## треугольников; по ней — центр, ширина и в какую комнату смотрит окно. В каждое окно изнутри — мягкий
## прожектор: свет неба падает в комнату и на пол, а стену вокруг окна не освещает (она темнее, как в жизни).
## Окна на солнечной стороне — теплее и ярче. В комнатах с окнами лампы днём выключены (lights.day_rooms).
var daylight_rooms := {}            # комнаты, где есть окна (днём свет — от них)
var _window_lights: Array = []


func find_windows() -> Array:
	var out: Array = []
	var meshes: Array = building.find_children("WindowSills*", "MeshInstance3D", true, false)
	# стеклянные стены холла и окна входного блока — без подоконников: окна по самим стёклам
	for nm in ["EntranceBlock_Window_Glass", "Lobby_CurtainWall_Doors"]:
		var g = node(nm)
		if g is MeshInstance3D:
			meshes.append(g)
	for mi in meshes:
		var m: MeshInstance3D = mi
		if m.mesh == null:
			continue
		var is_glass: bool = not String(m.name).begins_with("WindowSills")
		var xf: Transform3D = m.global_transform
		var f: PackedVector3Array = m.mesh.get_faces()
		var tris: Array = []                      # [центр, 3 вершины]
		for i in range(0, f.size(), 3):
			var a: Vector3 = xf * f[i]
			var b: Vector3 = xf * f[i + 1]
			var c: Vector3 = xf * f[i + 2]
			tris.append([(a + b + c) / 3.0, a, b, c])
		# группы: соседние треугольники ближе 0,6 м по горизонтали (подоконники разных окон — дальше)
		var parent: Array = []
		for i in tris.size():
			parent.append(i)
		var grid := {}
		for i in tris.size():
			var p: Vector3 = tris[i][0]
			var key := Vector3i(floori(p.x / 0.6), floori(p.y / 0.6), floori(p.z / 0.6))
			for dx in [-1, 0, 1]:
				for dy in [-1, 0, 1]:
					for dz in [-1, 0, 1]:
						var k2: Vector3i = key + Vector3i(dx, dy, dz)
						if grid.has(k2):
							for j in grid[k2]:
								var q: Vector3 = tris[j][0]
								if Vector2(p.x - q.x, p.z - q.z).length() < 0.6 and absf(p.y - q.y) < 0.3:
									var ra: int = _win_root(parent, i)
									var rb: int = _win_root(parent, j)
									if ra != rb:
										parent[ra] = rb
			if not grid.has(key):
				grid[key] = []
			grid[key].append(i)
		var groups := {}
		for i in tris.size():
			var r: int = _win_root(parent, i)
			if not groups.has(r):
				groups[r] = AABB(tris[i][1], Vector3.ZERO)
			var bb: AABB = groups[r]
			for v in [tris[i][1], tris[i][2], tris[i][3]]:
				bb = bb.expand(v)
			groups[r] = bb
		for r in groups:
			var bb: AABB = groups[r]
			var along_x: bool = bb.size.x >= bb.size.z
			var width: float = bb.size.x if along_x else bb.size.z
			if width < 0.5 or (not is_glass and width > 4.5):
				continue
			var n: Vector3 = Vector3(0, 0, 1) if along_x else Vector3(1, 0, 0)
			var ax: Vector3 = Vector3(1, 0, 0) if along_x else Vector3(0, 0, 1)
			# длинная стеклянная стена — участками по ~2 м
			var segs: int = maxi(1, roundi(width / 2.2))
			for k in segs:
				var c: Vector3 = bb.get_center() + ax * ((float(k) + 0.5) / float(segs) - 0.5) * width
				c.y = bb.position.y + 0.1 if is_glass else bb.end.y
				if is_glass and _near_window(out, c):
					continue
				var inside_a: Dictionary = room_at(c + n * 0.8 + Vector3(0, 0.5, 0))
				var inside_b: Dictionary = room_at(c - n * 0.8 + Vector3(0, 0.5, 0))
				if inside_a.is_empty() == inside_b.is_empty():
					continue                      # окно между комнатами или вне здания
				var inward: Vector3 = n if not inside_a.is_empty() else -n
				var room: Dictionary = inside_a if not inside_a.is_empty() else inside_b
				out.append({"pos": c, "in": inward, "width": width / float(segs), "room": str(room["id"])})
	return out


static func _near_window(wins: Array, p: Vector3) -> bool:
	for w in wins:
		var q: Vector3 = w["pos"]
		if Vector2(p.x - q.x, p.z - q.z).length() < 1.0 and absf(p.y - q.y) < 1.5:
			return true
	return false


static func _win_root(parent: Array, i: int) -> int:
	while parent[i] != i:
		parent[i] = parent[parent[i]]
		i = parent[i]
	return i


func _daylight_windows(to_sun: Vector3) -> void:
	for l in _window_lights:
		if is_instance_valid(l):
			l.queue_free()
	_window_lights.clear()
	var wins: Array = find_windows()
	var flat_sun := Vector3(to_sun.x, 0.0, to_sun.z).normalized()
	var used := 0
	for w in wins:
		if (w["pos"] as Vector3).y > 7.0:
			continue                              # в главе 6 — только 1-й и 2-й этажи (меньше источников для M1)
		used += 1
		var inward: Vector3 = w["in"]
		var sunny: float = clampf(-inward.dot(flat_sun), 0.0, 1.0)      # окно смотрит на солнце
		var l := SpotLight3D.new()
		l.light_color = Color(0.95, 0.97, 1.0).lerp(Color(1.0, 0.97, 0.92), sunny)   # дневной свет — нейтральный
		l.light_energy = (1.5 + 0.6 * sunny) * clampf(float(w["width"]) / 1.4, 0.7, 1.6)
		l.spot_range = 8.0
		l.spot_angle = 80.0
		l.spot_angle_attenuation = 0.6
		l.spot_attenuation = 1.0
		l.light_specular = 0.0                     # окно — большой мягкий источник: точечного блика на коже и лаке нет
		l.light_volumetric_fog_energy = 0.15
		l.shadow_enabled = false
		l.distance_fade_enabled = true
		l.distance_fade_begin = 28.0
		l.distance_fade_length = 10.0
		add_child(l)
		var p: Vector3 = (w["pos"] as Vector3) + inward * 0.12 + Vector3(0, 0.95, 0)
		l.global_transform = Transform3D(Basis.looking_at((inward + Vector3(0, -0.45, 0)).normalized(), Vector3.UP), p)
		l.set_meta("in", inward)
		lights.confine(l, lights.storey_of(p.y))
		daylight_rooms[w["room"]] = true
		_window_lights.append(l)
	stats["daylight_windows"] = used
	print("Daylight: %d windows lit (of %d), %d rooms with windows" % [used, wins.size(), daylight_rooms.size()])
	lights.day_rooms(daylight_rooms)


# Grime that follows causes instead of being sprinkled evenly (textures made by tools/grime_gen.py). The wall
# mask is one storey high and lined up with the floors (they are exactly 3.3 m apart, the lowest at 1.2 m):
# a dirty band and scuffs at the bottom of the walls, leak stains with tide marks and drips coming down
# from the ceiling, a dusty line under it, old slightly uneven paint in between. Ceilings get a few
# yellowed leak stains, floors a faint unevenness. Doors are left out: they turn, and grime laid in world
# space would slide over them.
const GRIME_WALL := ["M_Paint_WallBlue", "M_Paint_WallPeach", "M_Paint_WallBeige", "M_Plaster_White",
	"M_Tile_WallWhite", "M_Wallpaper_Geometric", "M_Wallpaper_Floral", "M_Concrete_Interior"]
const GRIME_CEILING := ["M_Ceiling_Paint"]
const GRIME_FLOOR := ["M_Linoleum_Brown", "M_Linoleum_Parquet", "M_Terrazzo", "M_Tile_FloorCeramic"]
const STOREY := 3.3
const FIRST_FLOOR := 1.2


func _grime(m: BaseMaterial3D, tex: Texture2D, scale: Vector3, offset: Vector3) -> void:
	m.detail_enabled = true
	m.detail_blend_mode = BaseMaterial3D.BLEND_MODE_MUL
	m.detail_albedo = tex
	m.detail_uv_layer = BaseMaterial3D.DETAIL_UV_2
	m.uv2_triplanar = true
	m.uv2_world_triplanar = true
	m.uv2_triplanar_sharpness = 8.0
	m.uv2_scale = scale
	m.uv2_offset = offset
	m.roughness = minf(1.0, m.roughness + 0.06)


## Indoors there is no sky to reflect, so fully metallic atlas regions would render black: tone metal down.
## Walls, floors and ceilings get grime laid over them in world space (so it never repeats tile by tile),
## lamp glass glows less, and window glass is a little dirty, so it no longer reads as an invisible wall.
## Текстуры стен, полов и фасада — свои (сгенерированы автором игры, поправлены tools/user_assets/), в той же
## раскладке UV, что старые: имя материала → [цвет, нормаль, ORM (R — затенение, G — шероховатость)].
const TEX_SET := {
	"M_Paint_WallBeige": ["wall_beige_albedo", "wall_beige_normal", "wall_beige_orm"],
	"M_Paint_WallBlue": ["wall_blue_albedo", "wall_blue_normal", "wall_blue_orm"],
	"M_Paint_WallPeach": ["wall_peach_albedo", "wall_peach_normal", "wall_peach_orm"],
	"M_Tile_WallWhite": ["wall_tile_albedo", "wall_tile_normal", "wall_tile_orm"],
	"M_Wallpaper_Floral": ["wallpaper_floral_albedo", "wallpaper_floral_normal", "wallpaper_floral_orm"],
	"M_Wallpaper_Geometric": ["wallpaper_geometric_albedo", "wallpaper_geometric_normal", "wallpaper_geometric_orm"],
	"M_Ceiling_Paint": ["plaster_albedo", "plaster_normal", "plaster_orm"],
	"M_Plaster_White": ["plaster_albedo", "plaster_normal", "plaster_orm"],
	"M_Linoleum_Brown": ["linoleum_albedo", "linoleum_normal", "linoleum_orm"],
	"M_Linoleum_Parquet": ["parquet_albedo", "parquet_normal", "parquet_orm"],
	"M_Tile_FloorCeramic": ["floor_ceramic_albedo", "floor_ceramic_normal", "floor_ceramic_orm"],
	"M_Terrazzo": ["terrazzo_albedo", "terrazzo_normal", "terrazzo_orm"],
	"M_Wood_DoorDark": ["door_albedo", "door_normal", "door_orm"],
	# снаружи: фасадные панели, цоколь, карнизы, отмостка, кровля
	"M_Concrete_FacadeWall": ["ext_facade_wall_albedo", "ext_facade_wall_normal", "ext_facade_wall_orm"],
	"M_Concrete_FacadePanel": ["ext_facade_panel_albedo", "ext_facade_panel_normal", "ext_facade_panel_orm"],
	"M_Concrete_Weathered": ["ext_concrete_weathered_albedo", "ext_concrete_weathered_normal", "ext_concrete_weathered_orm"],
	"M_Concrete_Trim": ["ext_concrete_trim_albedo", "ext_concrete_trim_normal", "ext_concrete_trim_orm"],
	"M_Concrete_Paving": ["ext_paving_albedo", "ext_paving_normal", "ext_paving_orm"],
	"M_Concrete_Interior": ["ext_concrete_interior_albedo", "ext_concrete_interior_normal", "ext_concrete_interior_orm"],
	"M_Roofing_Bitumen": ["ext_roofing_albedo", "ext_roofing_normal", "ext_roofing_orm"],
	"M_Ceramic_Tile_RedBrown": ["ext_brick_albedo", "ext_brick_normal", "ext_brick_orm"],
}


## Свои 3D-модели мебели вместо коробочных: положи <тип>.glb в sanatorium/models/ (типы — ниже и в таблице
## моделей). Все предметы этого типа в здании (и в прологе) заменятся: новая модель встаёт ровно на место старой
## (та же точка опоры и поворот), старая прячется (её имя и место остаются — сюжет их использует).
## Модель: 1 единица = 1 м, опора — на полу под центром предмета, спинка/изголовье — к −Z (в Blender: к +Y,
## лицом к виду «Спереди»). Свой коллайдер не нужен: столкновения остаются прежние (коробки из level.json).
const MODELS_DIR := "res://sanatorium/models/"
const MODEL_TYPES := [
	"armchair", "armchair_beige", "armchair_red", "bar_counter", "bathtub", "bed_a", "bed_b", "bed_hosp",
	"bed_strip", "bedside", "bench", "billiard", "bin", "binders", "boiler", "bookcase", "books", "bucket",
	"buvette", "call_panel", "carafe", "chair", "chair_soft", "chair_tube", "charcot_console", "cinema_row",
	"cleaning_cart", "clock", "coat_hooks", "coat_stand", "crates", "cubicle", "cubicle_wide", "cue_rack",
	"curtain_rail", "curtain_rail_s", "desk_office", "desk_small", "desk_wide", "dishwasher", "duct",
	"elec_cabinet", "elec_panel_wall", "ex_bike", "exam_couch", "filing", "fire_ext", "fridge", "fridge_ind",
	"fuse_box", "game_chess", "game_dominoes", "goods_rack", "grab_bar", "grab_bar_l", "grab_bar_v",
	"grab_fold", "gym_bench", "hose_cabinet", "hydro_bath", "inhaler", "instrument_table", "iv_stand", "kettle",
	"kitchen_hood", "kitchen_sink", "lab_rack", "laundry_cart", "linen_rack", "locker", "luggage_rack",
	"massage_table", "med_cabinet", "medbox_rack", "microscope", "mirror", "notice_board", "oxygen",
	"painting_1", "painting_2", "painting_3", "palm", "paper_stack", "peeler", "physio_device", "piano",
	"plant_stand", "prep_table", "projector", "pump", "radio", "recliner", "safe", "samovar", "scale", "screen",
	"seat_row", "shower", "shower_cubicle", "shower_s", "shower_seat", "shower_tray", "sink", "sofa_beige",
	"sofa_brown", "sofa_red", "stage", "stool", "stove", "stretcher", "suitcase_a", "suitcase_b", "table_cloth",
	"table_coffee", "table_lab", "table_read", "table_round", "table_small", "table_sq", "tea_shelf",
	"telephone", "toilet", "tool_rack", "towel_rail", "travel_bag", "tv_cabinet", "tv_small", "urinal", "vase",
	"wall_bars", "wardrobe", "wardrobe_wide", "wheelchair", "workbench", "Radiator"
]
## Свои модели автора под другими именами: тип предмета в здании → модели (если своих <тип>.glb нет).
## Кровати — советские металлические (epi_bed — застеленная, epi_bed_2 — голый матрас), шкафчик персонала,
## капельница, батарея с трубами, полка в ванной с полотенцами.
const MODEL_ALIASES := {
	"bed_a": ["epi_bed"], "bed_b": ["epi_bed"], "bed_hosp": ["epi_bed"], "bed_strip": ["epi_bed_2"],
	"locker": ["epi_cabinet"], "iv_stand": ["epi_iv"], "Radiator": ["radiator"], "towel_rail": ["bath_shelf"],
}
## Ещё варианты к своим моделям типа (больничная тумбочка — среди тумбочек).
const MODEL_EXTRA := {"bedside": ["epi_cabinet_2"]}
## Свои модели автора — в настоящем размере (уже приведены к нему, tools/user_assets/fix_models.py): старые коробки
## здания бывают меньше настоящих вещей, и раньше модели под них ужимались (каталка — до 67 %, тумбочка — до 62 %).
## Уменьшаем, только если модель больше коробки во столько раз, что явно не помещается (SWAP_FIT, по умолчанию 2).
## Насколько модель может быть шире (x) и глубже (z) старой коробки. Батарея — с трубами вдоль
## стены, полка — глубже вешалки для полотенец.
const SWAP_FIT := {"Radiator": Vector2(2.05, 99.0), "towel_rail": Vector2(1.3, 99.0)}
## Столики между креслами: из вариантов модели берём те, что влезают в старую коробку (ширина 1.16 / 0.73 / 0.56 м —
## большой стол между двумя креслами въезжал в оба). Не влезает ни один — самый маленький.
const SNUG_TYPES := ["table_small"]
static var _variant_box := {}


static func _snug_variant(paths: Array, ob: AABB, key: String, scenes: Dictionary) -> String:
	var fits: Array = []
	var best := ""
	var best_k := -1.0
	for p in paths:
		if not _variant_box.has(p):
			if not scenes.has(p):
				scenes[p] = load(p)
			var inst: Node3D = (scenes[p] as PackedScene).instantiate()
			_variant_box[p] = _scene_aabb(inst)
			inst.free()
		var nb: AABB = _variant_box[p]
		var k: float = minf(ob.size.x / maxf(nb.size.x, 0.01), ob.size.z / maxf(nb.size.z, 0.01))
		if k >= 0.97:
			fits.append(p)
		if k > best_k:
			best_k = k
			best = p
	if not fits.is_empty():
		return fits[absi(hash(key)) % fits.size()]
	return best


## Тип предмета по имени узла: самый длинный тип из MODEL_TYPES, с которого начинается имя
## («armchair_beige_F2_001» → armchair_beige, «chair_EB_BAR_003» → chair). "" — не мебель.
static func model_type(node_name: String) -> String:
	var best := ""
	for t in MODEL_TYPES:
		var ts: String = t
		if ts.length() > best.length() and (node_name == ts or node_name.begins_with(ts + "_")):
			best = ts
	return best


## Варианты одного типа: <тип>.glb и <тип>__1.glb … <тип>__9.glb — предметы в разных комнатах берут разные
## (выбор по имени узла, всегда один и тот же). Модель ставится на место старой коробки: по центру по X, на тот
## же низ, спинкой к той же стене (−Z), и не шире старой больше чем на 15 % (иначе врежется в соседей).
## SWAP_TOP — у настенных предметов, где важна высота верха (раковина), а не низа.
const SWAP_TOP := {"sink": 0.86}


static func model_variants(t: String) -> Array:
	var out: Array = []
	var base: String = MODELS_DIR + t
	if ResourceLoader.exists(base + ".glb"):
		out.append(base + ".glb")
	for k in range(1, 10):
		if ResourceLoader.exists("%s__%d.glb" % [base, k]):
			out.append("%s__%d.glb" % [base, k])
	if out.is_empty():
		for a in MODEL_ALIASES.get(t, []):
			if ResourceLoader.exists(MODELS_DIR + a + ".glb"):
				out.append(MODELS_DIR + a + ".glb")
	if not out.is_empty():
		for a in MODEL_EXTRA.get(t, []):
			if ResourceLoader.exists(MODELS_DIR + a + ".glb"):
				out.append(MODELS_DIR + a + ".glb")
	return out


static func has_model(t: String) -> bool:
	return not model_variants(t).is_empty()


static func _scene_aabb(n: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for g in n.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = g
		if mi.mesh == null:
			continue
		var xf: Transform3D = Transform3D.IDENTITY
		var p: Node = mi
		while p != n and p is Node3D:
			xf = (p as Node3D).transform * xf
			p = p.get_parent()
		var b: AABB = xf * mi.mesh.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


static var shrunk := {}              # тип → во сколько раз пришлось уменьшить свою модель (отладка)


static func swap_models(root: Node) -> int:
	var have := {}
	for t in MODEL_TYPES:
		var v: Array = model_variants(t)
		if not v.is_empty():
			have[t] = v
	if have.is_empty():
		return 0
	var scenes := {}
	var n := 0
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var old: MeshInstance3D = mi
		var t := model_type(String(old.name))
		if t == "" or not have.has(t) or not old.visible or old.mesh == null:
			continue
		var paths: Array = have[t]
		var path: String = paths[absi(hash(String(old.name))) % paths.size()]
		if paths.size() > 1 and t in SNUG_TYPES:
			path = _snug_variant(paths, old.mesh.get_aabb(), String(old.name), scenes)
		if not scenes.has(path):
			scenes[path] = load(path)
		var ps: PackedScene = scenes[path]
		if ps == null:
			continue
		var inst: Node3D = ps.instantiate()
		var holder := Node3D.new()
		holder.name = String(old.name) + "_model"
		old.get_parent().add_child(holder)
		holder.transform = old.transform
		holder.add_child(inst)
		var ob: AABB = old.mesh.get_aabb()
		var nb: AABB = _scene_aabb(inst)
		var k := 1.0
		var fit: Vector2 = SWAP_FIT.get(t, Vector2(2.0, 2.0))
		if nb.size.x > 0.05 and ob.size.x > 0.05:
			k = minf(k, ob.size.x * fit.x / nb.size.x)
		if nb.size.z > 0.05 and ob.size.z > 0.05:
			k = minf(k, ob.size.z * fit.y / nb.size.z)
		inst.scale = Vector3.ONE * k
		if k < 0.98:
			shrunk[t] = minf(float(shrunk.get(t, 1.0)), k)
		nb = AABB(nb.position * k, nb.size * k)
		var y: float = ob.position.y - nb.position.y
		if SWAP_TOP.has(t):
			y = float(SWAP_TOP[t]) - nb.end.y
		inst.position = Vector3(ob.get_center().x - nb.get_center().x, y, ob.position.z - nb.position.z)
		for g in inst.find_children("*", "GeometryInstance3D", true, false):
			var gi: GeometryInstance3D = g
			gi.visibility_range_end = old.visibility_range_end
			gi.visibility_range_end_margin = old.visibility_range_end_margin
			gi.visibility_range_fade_mode = old.visibility_range_fade_mode
			gi.layers = old.layers
		old.visible = false
		n += 1
	return n


## Свои модели мебели — в настоящем размере, а места в здании рассчитаны под старые коробки: кресло шире коробки
## и въезжало в журнальный столик рядом, стул — в тумбочку. Кресла, стулья, табуреты и т. п. отодвигаем вдоль
## стены (по своей оси X — спинка остаётся у стены) ровно настолько, чтобы не задевать соседа, и только если после
## этого предмет целиком в своей комнате.
const MOVABLE := ["armchair", "armchair_beige", "armchair_red", "chair", "chair_soft", "chair_tube", "stool",
	"recliner", "iv_stand", "plant_stand", "coat_stand", "bin", "wheelchair", "laundry_cart", "cleaning_cart", "bedside",
	"stretcher", "oxygen", "scale", "tv_cabinet", "palm"]
## Настенное и мелкое на мебели — не мешает (батарея с трубами идёт вдоль всей стены за креслами).
const NOT_OBSTACLE := ["Radiator", "painting_1", "painting_2", "painting_3", "clock", "notice_board", "mirror",
	"grab_bar", "grab_bar_l", "grab_bar_v", "grab_fold", "call_panel", "fire_ext", "fuse_box", "elec_panel_wall",
	"curtain_rail", "curtain_rail_s", "towel_rail", "coat_hooks", "duct", "kitchen_hood", "hose_cabinet", "elec_cabinet"]


func _footprint(xf: Transform3D, box: AABB) -> PackedVector2Array:
	var out := PackedVector2Array()
	for c in [Vector3(box.position.x, 0, box.position.z), Vector3(box.end.x, 0, box.position.z),
			Vector3(box.end.x, 0, box.end.z), Vector3(box.position.x, 0, box.end.z)]:
		var w: Vector3 = xf * c
		out.append(Vector2(w.x, w.z))
	return out


static func _proj(poly: PackedVector2Array, ax: Vector2) -> Vector2:
	var lo := INF
	var hi := -INF
	for p in poly:
		var d: float = p.dot(ax)
		lo = minf(lo, d)
		hi = maxf(hi, d)
	return Vector2(lo, hi)


## Насколько многоугольники перекрываются (наименьшее по осям; ≤ 0 — не касаются).
static func _overlap(a: PackedVector2Array, b: PackedVector2Array) -> float:
	var best := INF
	for poly in [a, b]:
		for i in 2:
			var e: Vector2 = poly[i + 1] - poly[i]
			if e.length() < 1e-5:
				continue
			var ax := Vector2(-e.y, e.x).normalized()
			var pa := _proj(a, ax)
			var pb := _proj(b, ax)
			best = minf(best, minf(pa.y, pb.y) - maxf(pa.x, pb.x))
	return best


## Насколько многоугольник вылезает за прямоугольники комнаты (0 — целиком внутри). Кресло у окна спинкой и так
## заходит за край на пару сантиметров — его можно сдвигать вдоль стены, лишь бы не вылезло ещё дальше.
func _outside_by(poly: PackedVector2Array, room: Dictionary) -> float:
	var worst := 0.0
	for p in poly:
		var best := INF
		for q in room["rects"]:
			var dx: float = maxf(maxf(float(q[0]) - p.x, p.x - float(q[1])), 0.0)
			var dz: float = maxf(maxf(float(q[2]) - p.y, p.y - float(q[3])), 0.0)
			best = minf(best, Vector2(dx, dz).length())
		worst = maxf(worst, best)
	return worst


func _inside_room(poly: PackedVector2Array, y: float, room: Dictionary) -> bool:
	for p in poly:
		var ok := false
		for q in room["rects"]:
			if p.x >= float(q[0]) - 0.06 and p.x <= float(q[1]) + 0.06 and p.y >= float(q[2]) - 0.06 and p.y <= float(q[3]) + 0.06:
				ok = true
				break
		if not ok:
			return false
	return true


## Что стоит на полу, а висело в паре сантиметров над ним (у ширм и тележек в модели здания нет ножек и колёс,
## коробка поднята на 10–15 см): опускаем на пол своего этажа.
const FLOOR_TYPES := ["screen", "cleaning_cart", "laundry_cart", "stretcher", "bucket", "crates", "bin",
	"coat_stand", "plant_stand", "iv_stand", "oxygen", "scale", "stool", "chair", "chair_soft", "chair_tube",
	"armchair", "armchair_beige", "armchair_red", "recliner", "sofa_beige", "sofa_brown", "sofa_red", "bench",
	"bed_a", "bed_b", "bed_hosp", "bed_strip", "wardrobe", "wardrobe_wide", "locker", "filing", "bookcase",
	"bedside", "tv_cabinet", "desk_office", "desk_small", "desk_wide", "table_sq", "table_round", "table_cloth",
	"table_coffee", "table_read", "table_small", "table_lab", "exam_couch", "massage_table", "med_cabinet",
	"wheelchair", "gym_bench", "ex_bike", "piano", "safe", "fridge", "goods_rack", "linen_rack", "luggage_rack"]


## Бежевые диваны в модели здания взяли из атласа кусок дерева — выглядели фанерными ящиками. Обиваем тканью
## (твид, текстура по миру — без растяжек на любой форме).
func upholster() -> int:
	var tex: Texture2D = load("res://sanatorium/assets/tex/fabric_tweed.jpg") if ResourceLoader.exists("res://sanatorium/assets/tex/fabric_tweed.jpg") else null
	if tex == null:
		return 0
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.albedo_color = Color(0.95, 0.92, 0.88)
	m.roughness = 0.95
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(2.4, 2.4, 2.4)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var n := 0
	for g in building.find_children("sofa_beige*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = g
		if mi.visible and mi.mesh:
			mi.material_override = m
			n += 1
	return n


## После всех замен мелочь сверху (чемодан на шкафу, радио, книги) могла остаться в паре сантиметров над опорой:
## у новой модели шкафа верх ниже старой коробки. Опора — самый высокий верх видимой вещи здания под серединой
## предмета (не выше его низа + 2 см); зазор 1–25 см убираем.
func settle_items() -> int:
	var grid := {}
	for g in building.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = g
		if not m.is_visible_in_tree() or m.mesh == null:
			continue
		var b: AABB = m.global_transform * m.get_aabb()
		if b.size.x > 3.0 or b.size.z > 3.0 or b.size.y > 2.6 or b.size.length() < 0.03:
			continue
		for x in range(floori(b.position.x / 2.0), floori(b.end.x / 2.0) + 1):
			for z in range(floori(b.position.z / 2.0), floori(b.end.z / 2.0) + 1):
				var k := Vector2i(x, z)
				if not grid.has(k):
					grid[k] = []
				grid[k].append([m, b])
	var n := 0
	for g in building.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = g
		if not (model_type(String(m.name)) in ON_TOP):
			continue
		var holder: Node3D = m.get_parent().get_node_or_null(String(m.name) + "_model") as Node3D
		var nd: Node3D = holder if holder else m
		if not nd.is_visible_in_tree():
			continue
		var b: AABB = _world_aabb(nd)
		var c: Vector3 = b.get_center()
		var top := FIRST_FLOOR + floorf((b.position.y - FIRST_FLOOR + 0.05) / STOREY) * STOREY
		for sp in grid.get(Vector2i(floori(c.x / 2.0), floori(c.z / 2.0)), []):
			var sm: MeshInstance3D = sp[0]
			if sm == m or nd.is_ancestor_of(sm):
				continue
			var sb: AABB = sp[1]
			if c.x < sb.position.x or c.x > sb.end.x or c.z < sb.position.z or c.z > sb.end.z:
				continue
			if sb.end.y > top and sb.end.y <= b.position.y + 0.02:
				top = sb.end.y
		var gap: float = b.position.y - top
		if gap > 0.01 and gap < 0.25:
			nd.global_position.y -= gap
			n += 1
	return n


func ground_furniture() -> int:
	var n := 0
	for g in building.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = g
		var t := model_type(String(m.name))
		if not (t in FLOOR_TYPES):
			continue
		var holder: Node3D = m.get_parent().get_node_or_null(String(m.name) + "_model") as Node3D
		var nd: Node3D = holder if holder else m
		if holder == null and (not m.visible or m.mesh == null):
			continue
		var b: AABB = _world_aabb(nd)
		if b.size.length() < 0.05:
			continue
		var floor_y: float = FIRST_FLOOR + floorf((b.position.y - FIRST_FLOOR + 0.05) / STOREY) * STOREY
		var gap: float = b.position.y - floor_y
		if gap > 0.02 and gap < 0.3:
			nd.global_position.y -= gap
			n += 1
	return n


var moved_furniture: Array = []     # [план до сдвига (Rect2), низ, верх, сдвиг] — коллизии из level.json сдвигаем так же


func separate_furniture() -> int:
	var items: Array = []          # [узел, тип, AABB в своих координатах, низ, верх]
	for g in building.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = g
		var t := model_type(String(m.name))
		if t == "" or t in ON_TOP or t in NOT_OBSTACLE:
			continue
		var holder: Node3D = m.get_parent().get_node_or_null(String(m.name) + "_model") as Node3D
		var nd: Node3D = holder if holder else m
		if holder == null and (not m.visible or m.mesh == null):
			continue
		var box: AABB = _scene_aabb(holder) if holder else m.mesh.get_aabb()
		var wb: AABB = nd.global_transform * box
		items.append([nd, t, box, wb.position.y, wb.end.y])
	var cell := {}
	for i in items.size():
		var p: Vector3 = (items[i][0] as Node3D).global_position
		var key := Vector3i(floori(p.x / 3.0), floori(p.y / 3.0), floori(p.z / 3.0))
		if not cell.has(key):
			cell[key] = []
		cell[key].append(i)
	# мелочи сверху (радио, ваза, книги на тумбочке) едут вместе со своей мебелью
	var tops: Array = []
	for g in building.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = g
		if not (model_type(String(m.name)) in ON_TOP):
			continue
		var holder: Node3D = m.get_parent().get_node_or_null(String(m.name) + "_model") as Node3D
		tops.append(holder if holder else m)
		if holder:
			tops.append(m)
	var moved := 0
	for i in items.size():
		if not (items[i][1] in MOVABLE):
			continue
		var a: Node3D = items[i][0]
		var room: Dictionary = room_at(a.global_position + Vector3(0, 0.4, 0))
		var start_pos: Vector3 = a.global_position
		var worst0: float = _worst_overlap(i, items, cell)
		if worst0 < 0.02:
			continue
		var top_pos := {}
		for tp in tops:
			top_pos[tp] = (tp as Node3D).global_position
		for pass_i in 3:
			var pa: PackedVector2Array = _footprint(a.global_transform, items[i][2])
			var hit := false
			var k: Vector3i = Vector3i(floori(a.global_position.x / 3.0), floori(a.global_position.y / 3.0), floori(a.global_position.z / 3.0))
			for dx in [-1, 0, 1]:
				for dz in [-1, 0, 1]:
					for j in cell.get(k + Vector3i(dx, 0, dz), []):
						if j == i or hit:
							continue
						if float(items[j][4]) < float(items[i][3]) + 0.05 or float(items[j][3]) > float(items[i][4]) - 0.05:
							continue                                    # по высоте не пересекаются
						var pb: PackedVector2Array = _footprint((items[j][0] as Node3D).global_transform, items[j][2])
						if _overlap(pa, pb) < 0.02:
							continue
						# сначала вдоль стены (своя ось X — спинка остаётся у стены), не вышло — назад/вперёд (ось Z):
						# кресла у окна стоят боком к стене, лицом к столику между ними
						var axes: Array = [a.global_transform.basis.x]
						if not String(room.get("kind", "")).contains("corridor"):
							axes.append(a.global_transform.basis.z)        # в коридоре кресло вперёд не выдвигаем
						for ax3 in axes:
							if hit:
								break
							var ax := Vector2(ax3.x, ax3.z).normalized()
							var ia := _proj(pa, ax)
							var ib := _proj(pb, ax)
							var ca: float = (ia.x + ia.y) * 0.5
							var cb: float = (ib.x + ib.y) * 0.5
							var tries: Array = [ib.y - ia.x + 0.03, ib.x - ia.y - 0.03]
							if ca < cb:
								tries.reverse()
							for dsp in tries:
								if absf(dsp) > 0.6:
									continue
								var off := Vector3(ax.x, 0, ax.y) * float(dsp)
								var moved_poly := PackedVector2Array()
								for q in pa:
									moved_poly.append(q + Vector2(off.x, off.z))
								if room.is_empty() or _outside_by(moved_poly, room) <= maxf(_outside_by(pa, room), 0.06) + 0.01:
									for tp in tops:
										var tn: Node3D = tp
										var tpos: Vector3 = tn.global_position
										if tpos.y > float(items[i][4]) - 0.45 and tpos.y < float(items[i][4]) + 0.6 \
												and Geometry2D.is_point_in_polygon(Vector2(tpos.x, tpos.z), pa):
											tn.global_position += off
									a.global_position += off
									moved += 1
									hit = true
									break
			if not hit:
				break
		if a.global_position != start_pos and _worst_overlap(i, items, cell) > worst0 - 0.02:
			a.global_position = start_pos                     # зажат между двумя — сдвиг не помог: как было
			for tp in tops:
				(tp as Node3D).global_position = top_pos[tp]
		if a.global_position != start_pos:                    # коллизия этой мебели поедет следом
			var fp0: PackedVector2Array = _footprint(Transform3D(a.global_transform.basis, start_pos), items[i][2])
			var lo := Vector2(INF, INF)
			var hi := Vector2(-INF, -INF)
			for q in fp0:
				lo = Vector2(minf(lo.x, q.x), minf(lo.y, q.y))
				hi = Vector2(maxf(hi.x, q.x), maxf(hi.y, q.y))
			moved_furniture.append([Rect2(lo, hi - lo).grow(0.05), float(items[i][3]) - 0.1, float(items[i][4]) + 0.1,
				a.global_position - start_pos])
	return moved


func _worst_overlap(i: int, items: Array, cell: Dictionary) -> float:
	var a: Node3D = items[i][0]
	var pa: PackedVector2Array = _footprint(a.global_transform, items[i][2])
	var k := Vector3i(floori(a.global_position.x / 3.0), floori(a.global_position.y / 3.0), floori(a.global_position.z / 3.0))
	var worst := 0.0
	for dx in [-1, 0, 1]:
		for dz in [-1, 0, 1]:
			for j in cell.get(k + Vector3i(dx, 0, dz), []):
				if j == i:
					continue
				if float(items[j][4]) < float(items[i][3]) + 0.05 or float(items[j][3]) > float(items[i][4]) - 0.05:
					continue
				worst = maxf(worst, _overlap(pa, _footprint((items[j][0] as Node3D).global_transform, items[j][2])))
	return worst


## Мелкие вещи, что лежат на мебели (чемодан на шкафу, книги на полке, радио на тумбочке): после замены мебели
## на свои модели её верх стал другим — вещь висела в воздухе или уходила внутрь. Ставим каждую на верх того,
## что под ней на самом деле (самая высокая мебель под её серединой, чей верх недалеко от её низа).
const ON_TOP := ["suitcase_a", "suitcase_b", "travel_bag", "books", "binders", "carafe", "radio", "telephone",
	"vase", "kettle", "samovar", "tv_small", "paper_stack", "game_chess", "game_dominoes", "microscope", "inhaler",
	"projector"]


static func _world_aabb(n: Node3D) -> AABB:
	var out := AABB()
	var first := true
	var list: Array = [n] if n is VisualInstance3D else []
	list.append_array(n.find_children("*", "VisualInstance3D", true, false))
	for v in list:
		if not (v as VisualInstance3D).is_visible_in_tree():
			continue
		var b: AABB = (v as VisualInstance3D).global_transform * (v as VisualInstance3D).get_aabb()
		out = b if first else out.merge(b)
		first = false
	return out


static func reseat_items(root: Node) -> int:
	var supports: Array = []        # [aabb, node]
	var items: Array = []           # [node, aabb]
	for c in root.find_children("*", "Node3D", true, false):
		var nd: Node3D = c
		var nm := String(nd.name)
		var is_holder := nm.ends_with("_model")
		var t := model_type(nm.trim_suffix("_model"))
		if t == "":
			continue
		if not is_holder and not (nd is MeshInstance3D and nd.visible):
			continue
		if not nd.is_visible_in_tree():
			continue
		var b := _world_aabb(nd)
		if b.size.length() < 0.01:
			continue
		if t in ON_TOP:
			items.append([nd, b])
		elif b.size.y > 0.25:
			if is_holder and (t.begins_with("table") or t.begins_with("desk") or t in ["bedside", "tv_cabinet", "bar_counter", "buvette", "wardrobe", "wardrobe_wide", "locker", "filing", "med_cabinet", "prep_table"]):
				var mt: float = main_top(nd)
				if mt > b.position.y + 0.2 and mt < b.end.y - 0.01:
					b = AABB(b.position, Vector3(b.size.x, mt - b.position.y, b.size.z))   # верх — столешница
			supports.append([b, nd])
	var n := 0
	for it in items:
		var nd: Node3D = it[0]
		var b: AABB = it[1]
		var floor_y: float = FIRST_FLOOR + roundf((b.position.y - FIRST_FLOOR) / STOREY) * STOREY
		if b.position.y - floor_y < 0.12:
			continue                                    # стоит на полу (чемодан под кроватью) — не трогать
		var c := b.get_center()
		var best := -1e9
		for sp in supports:
			var sb: AABB = sp[0]
			if c.x < sb.position.x or c.x > sb.end.x or c.z < sb.position.z or c.z > sb.end.z:
				continue
			var top: float = sb.end.y
			# верх опоры — рядом с низом вещи; если он намного выше, вещь стоит внутри (книги на полке шкафа)
			if top > b.position.y + 0.6 or top < b.position.y - 0.9:
				continue
			best = maxf(best, top)
		if best > -1e8 and absf(best - b.position.y) > 0.01:
			nd.global_position.y += best - b.position.y + 0.002
			n += 1
	return n


## Модель на месте старого предмета: копирует слои и дальность видимости (чтобы прятаться вместе с этажом).
static func _model_like(old: GeometryInstance3D, path: String) -> Node3D:
	var ps: PackedScene = load(path)
	if ps == null:
		return null
	var inst: Node3D = ps.instantiate()
	for g in inst.find_children("*", "GeometryInstance3D", true, false):
		var gi: GeometryInstance3D = g
		gi.visibility_range_end = old.visibility_range_end
		gi.visibility_range_end_margin = old.visibility_range_end_margin
		gi.visibility_range_fade_mode = old.visibility_range_fade_mode
		gi.layers = old.layers
	return inst


## Верх стола (в системе координат старого узла): у заменённого стола — по своей модели, по столешнице, а не по
## самой высокой точке (на моделях столов уже стоят бутылки и посуда — термос «вставал» на бутылку и висел).
static func _table_top(old: MeshInstance3D) -> float:
	var top: float = old.mesh.get_aabb().end.y
	var holder: Node = old.get_parent().get_node_or_null(String(old.name) + "_model")
	if holder is Node3D:
		var b := _scene_aabb(holder as Node3D)
		if b.size.y > 0.2:
			top = b.end.y
			var wt: float = main_top(holder as Node3D)
			if wt > -1e8:
				top = (old.global_transform.affine_inverse() * Vector3(0, wt, 0)).y if old.is_inside_tree() else wt
	return top


static var _top_cache := {}          # сетка → [высота (локально), площадь] самой большой горизонтальной грани


## Высота (в мире) самой большой обращённой вверх поверхности предмета — столешница, верх шкафа, сиденье;
## −1e9, если такой нет. Мелочи на столе (бутылки, посуда) по площади меньше и не мешают.
static func main_top(n: Node3D) -> float:
	var best_area := 0.0
	var best_y := -1e9
	var list: Array = n.find_children("*", "MeshInstance3D", true, false)
	if n is MeshInstance3D:
		list.append(n)
	for g in list:
		var mi: MeshInstance3D = g
		if mi.mesh == null or not mi.is_visible_in_tree():
			continue
		if not _top_cache.has(mi.mesh):
			var bins := {}
			for si in mi.mesh.get_surface_count():
				var arr: Array = mi.mesh.surface_get_arrays(si)
				var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
				var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
				var nt: int = (idx.size() if idx.size() > 0 else v.size()) / 3
				for t in nt:
					var a: Vector3 = v[idx[t * 3]] if idx.size() > 0 else v[t * 3]
					var b: Vector3 = v[idx[t * 3 + 1]] if idx.size() > 0 else v[t * 3 + 1]
					var c: Vector3 = v[idx[t * 3 + 2]] if idx.size() > 0 else v[t * 3 + 2]
					var cr: Vector3 = (b - a).cross(c - a)
					var ar: float = cr.length() * 0.5
					if ar < 1e-7 or cr.y / (ar * 2.0) < 0.9:
						continue
					var key: int = roundi((a.y + b.y + c.y) / 3.0 * 100.0)
					bins[key] = float(bins.get(key, 0.0)) + ar
			var bk := 0
			var ba := 0.0
			for k in bins:
				if float(bins[k]) > ba:
					ba = bins[k]
					bk = k
			_top_cache[mi.mesh] = [float(bk) / 100.0, ba]
		var e: Array = _top_cache[mi.mesh]
		var wy: float = (mi.global_transform * Vector3(0, float(e[0]), 0)).y
		var sc: float = mi.global_transform.basis.get_scale().x
		var area: float = float(e[1]) * sc * sc
		if area > best_area:
			best_area = area
			best_y = wy
	return best_y


## На столы — термос, кружка и хлеб (table_items, примерно на двух столах из трёх), на столики с инструментами —
## кардиомонитор (epi_monitor). Выбор по имени узла — всегда один и тот же.
const TABLE_ITEMS := ["table_sq", "table_round", "table_cloth", "table_coffee", "table_read"]


static func dress_tables(root: Node) -> int:
	var items := MODELS_DIR + "table_items.glb"
	var mon := MODELS_DIR + "epi_monitor.glb"
	var have_items := ResourceLoader.exists(items)
	var have_mon := ResourceLoader.exists(mon)
	var n := 0
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var old: MeshInstance3D = mi
		if old.mesh == null:
			continue
		var t := model_type(String(old.name))
		var h: int = absi(hash(String(old.name)))
		var path := ""
		if t in TABLE_ITEMS and have_items and h % 3 != 0:
			path = items
		elif t == "instrument_table" and have_mon and h % 2 == 0:
			path = mon
		if path == "":
			continue
		var inst := _model_like(old, path)
		if inst == null:
			continue
		var holder := Node3D.new()
		holder.name = String(old.name) + "_ontop"
		old.get_parent().add_child(holder)
		holder.transform = old.transform
		holder.add_child(inst)
		var c: Vector3 = old.mesh.get_aabb().get_center()
		inst.position = Vector3(c.x, _table_top(old) + 0.002, c.z)
		inst.rotation.y = float(h % 360) * PI / 180.0 if path == items else 0.0   # монитор — экраном в комнату
		n += 1
	return n


## Лампы: трубки (fluo) — своя лампа epi_lamp, голые лампочки (bulb) — эмалевый абажур story_void_lamp.
## Модель висит верхом у потолка там же, где старая; старая прячется (свет — от тех же источников).
const FIXTURE_MODELS := {"fluo": ["epi_lamp", 1.0], "bulb": ["story_void_lamp", 0.75]}


func swap_fixtures() -> int:
	var n := 0
	for f in level["fixtures"]:
		var kind: String = f["kind"]
		if not FIXTURE_MODELS.has(kind):
			continue
		var path: String = MODELS_DIR + str(FIXTURE_MODELS[kind][0]) + ".glb"
		if not ResourceLoader.exists(path):
			continue
		var old = node(f["name"])
		if not (old is MeshInstance3D) or (old as MeshInstance3D).mesh == null:
			continue
		var om: MeshInstance3D = old
		var inst := _model_like(om, path)
		if inst == null:
			continue
		var holder := Node3D.new()
		holder.name = String(om.name) + "_model"
		om.get_parent().add_child(holder)
		holder.transform = om.transform
		holder.add_child(inst)
		var k: float = FIXTURE_MODELS[kind][1]
		inst.scale = Vector3.ONE * k
		var ob: AABB = om.mesh.get_aabb()
		var nb := _scene_aabb(inst)
		nb = AABB(nb.position * k, nb.size * k)
		# длинная трубка — вдоль длинной стороны старой лампы
		if kind == "fluo" and ob.size.z > ob.size.x * 1.5:
			inst.rotation.y = PI * 0.5
			nb = AABB(Vector3(nb.position.z, nb.position.y, nb.position.x), Vector3(nb.size.z, nb.size.y, nb.size.x))
		var c: Vector3 = ob.get_center()
		inst.position = Vector3(c.x, ob.end.y - nb.end.y, c.z)
		om.visible = false
		n += 1
	return n


## Мебель, лестницы и крыша в модели здания собраны из коробок. У части из них грани разных деталей лежат в
## одной плоскости, смотрят в одну сторону и перекрываются: торцы всех кроватей (спинка и рама), площадки
## маршей, стёкла в рамах, крыша. Такие грани мерцают «рябью» (z-fighting) — «глючит низ кровати».
## Меньшую из двух граней утапливаем внутрь на 2,5 мм (третью — на 5 и т. д.): глазу не видно, мерцания нет.
const COPLANAR_FIX := ["bed_", "Stair", "Roof_Structures", "InteriorGlazing", "Lift_Machine", "projector_"]
const COPLANAR_STEP := 0.0025


static func fix_coplanar(root: Node) -> int:
	var done := {}
	var fixed := 0
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m3: MeshInstance3D = mi
		var nm := String(m3.name)
		var want := false
		for pre in COPLANAR_FIX:
			if nm.begins_with(pre):
				want = true
				break
		if not want or not (m3.mesh is ArrayMesh):
			continue
		var src: ArrayMesh = m3.mesh
		if not done.has(src):
			done[src] = _decoplanar(src)
		var out: ArrayMesh = done[src]
		if out:
			m3.mesh = out
			fixed += 1
	return fixed


static func _decoplanar(src: ArrayMesh) -> ArrayMesh:
	# все поверхности меша вместе: крыша спорит гранями разных материалов (кровля и парапет)
	var surfaces: Array = []
	var allv := PackedVector3Array()
	var alli := PackedInt32Array()
	var base := PackedInt32Array()
	for s in src.get_surface_count():
		var arr: Array = src.surface_get_arrays(s)
		surfaces.append(arr)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		base.append(allv.size())
		if src.surface_get_primitive_type(s) == Mesh.PRIMITIVE_TRIANGLES:
			var idx := PackedInt32Array()
			if arr[Mesh.ARRAY_INDEX] != null:
				idx = arr[Mesh.ARRAY_INDEX]
			if idx.is_empty():
				idx.resize(v.size())
				for i in v.size():
					idx[i] = i
			for i in idx:
				alli.append(i + allv.size())
		allv.append_array(v)
	if not _decoplanar_verts(allv, alli):
		return null
	for s in surfaces.size():
		var arr: Array = surfaces[s]
		var n: int = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		arr[Mesh.ARRAY_VERTEX] = allv.slice(base[s], base[s] + n)
	var out := ArrayMesh.new()
	for s in surfaces.size():
		out.add_surface_from_arrays(src.surface_get_primitive_type(s), surfaces[s])
		out.surface_set_material(s, src.surface_get_material(s))
		out.surface_set_name(s, src.surface_get_name(s))
	out.resource_name = src.resource_name
	return out


static func _uf_find(par: PackedInt32Array, i: int) -> int:
	while par[i] != i:
		par[i] = par[par[i]]
		i = par[i]
	return i


## v — вершины (меняются на месте), idx — треугольники. true, если что-то сдвинули.
static func _decoplanar_verts(v: PackedVector3Array, idx: PackedInt32Array) -> bool:
	# детали = связные куски треугольников с общими вершинами (у разных коробок вершины свои)
	var par := PackedInt32Array()
	par.resize(v.size())
	for i in v.size():
		par[i] = i
	var nt := idx.size() / 3
	for t in nt:
		for k in [1, 2]:
			var ra := _uf_find(par, idx[t * 3])
			var rb := _uf_find(par, idx[t * 3 + k])
			if ra != rb:
				par[rb] = ra
	var tn: Array = []
	var td := PackedFloat32Array()
	var comp := PackedInt32Array()
	var area := {}
	tn.resize(nt)
	td.resize(nt)
	comp.resize(nt)
	var buckets := {}
	var pairs := {}
	for t in nt:
		var a: Vector3 = v[idx[t * 3]]
		var b: Vector3 = v[idx[t * 3 + 1]]
		var c: Vector3 = v[idx[t * 3 + 2]]
		var n: Vector3 = (b - a).cross(c - a)
		var l := n.length()
		comp[t] = _uf_find(par, idx[t * 3])
		if l < 2e-6:
			tn[t] = Vector3.ZERO
			continue
		n /= l
		tn[t] = n
		td[t] = n.dot(a)
		area[comp[t]] = float(area.get(comp[t], 0.0)) + l * 0.5
		var key := Vector4i(roundi(n.x * 40.0), roundi(n.y * 40.0), roundi(n.z * 40.0), roundi(td[t] / 0.002))
		var cen := (a + b + c) / 3.0
		var probes: Array = [cen, a.lerp(cen, 0.15), b.lerp(cen, 0.15), c.lerp(cen, 0.15)]
		for dk in [-1, 0, 1]:
			var k2 := Vector4i(key.x, key.y, key.z, key.w + dk)
			if not buckets.has(k2):
				continue
			for u in buckets[k2]:
				if comp[u] == comp[t] or absf(td[u] - td[t]) > 0.002 or (tn[u] as Vector3).dot(n) < 0.999:
					continue
				var a2: Vector3 = v[idx[u * 3]]
				var b2: Vector3 = v[idx[u * 3 + 1]]
				var c2: Vector3 = v[idx[u * 3 + 2]]
				var cen2 := (a2 + b2 + c2) / 3.0
				var probes2: Array = [cen2, a2.lerp(cen2, 0.15), b2.lerp(cen2, 0.15), c2.lerp(cen2, 0.15)]
				var hit := false
				for q in probes:
					if Geometry3D.ray_intersects_triangle(q + n * 0.01, -n, a2, b2, c2) != null:
						hit = true
						break
				if not hit:
					for q in probes2:
						if Geometry3D.ray_intersects_triangle(q + n * 0.01, -n, a, b, c) != null:
							hit = true
							break
				if hit:
					pairs[Vector2i(mini(comp[t], comp[u]), maxi(comp[t], comp[u]))] = n
		if not buckets.has(key):
			buckets[key] = []
		buckets[key].append(t)
	if pairs.is_empty():
		return false
	# глубина: самая большая деталь остаётся на месте, каждая меньшая — на шаг глубже той, с которой спорит
	var comps: Array = []
	var partners := {}
	for pr in pairs:
		for c in [pr.x, pr.y]:
			if not partners.has(c):
				partners[c] = []
				comps.append(c)
		partners[pr.x].append(pr.y)
		partners[pr.y].append(pr.x)
	comps.sort_custom(func(x, y): return float(area.get(x, 0.0)) > float(area.get(y, 0.0)))
	var depth := {}
	for c in comps:
		var dep := 0.0
		for o in partners[c]:
			if depth.has(o):
				dep = maxf(dep, float(depth[o]) + COPLANAR_STEP)
		depth[c] = dep
	var moved := {}
	for t in nt:
		var dep: float = float(depth.get(comp[t], 0.0))
		if dep <= 0.0 or (tn[t] as Vector3) == Vector3.ZERO:
			continue
		for k in 3:
			var vi: int = idx[t * 3 + k]
			if not moved.has(vi):
				moved[vi] = true
				v[vi] -= (tn[t] as Vector3) * dep
	return not moved.is_empty()


static func retexture(m: BaseMaterial3D, files: Array) -> void:
	var dir := "res://sanatorium/assets/tex/%s.jpg"
	for f in files:
		if not ResourceLoader.exists(dir % f):
			return
	var alb: Texture2D = load(dir % files[0])
	var nrm: Texture2D = load(dir % files[1])
	var orm: Texture2D = load(dir % files[2])
	if alb == null or nrm == null or orm == null:
		return                                       # не загрузилось (не импортировано) — остаются старые текстуры
	m.albedo_texture = alb
	m.albedo_color = Color.WHITE
	m.normal_enabled = true
	m.normal_texture = nrm
	m.normal_scale = 1.0
	m.roughness_texture = orm
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.roughness = 1.0
	m.metallic_texture = null
	m.metallic = 0.0
	m.metallic_specular = 0.5
	m.ao_enabled = true
	m.ao_texture = orm
	m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.ao_light_affect = 0.0
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC


## Атлас мебели (tools/godot_assets/make_furniture_atlas.py): вдвое крупнее, настоящий шпон и ткани.
## Каналы ORM те же, что у модели (металл остаётся металлом) — меняются только сами текстуры.
static func retexture_atlas(m: BaseMaterial3D) -> void:
	var dir := "res://sanatorium/assets/tex/%s.jpg"
	for f in ["furniture_albedo", "furniture_normal", "furniture_orm"]:
		if not ResourceLoader.exists(dir % f):
			return
	var alb: Texture2D = load(dir % "furniture_albedo")
	var nrm: Texture2D = load(dir % "furniture_normal")
	var orm: Texture2D = load(dir % "furniture_orm")
	if alb == null or nrm == null or orm == null:
		return
	m.albedo_texture = alb
	m.normal_enabled = true
	m.normal_texture = nrm
	m.roughness_texture = orm
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.roughness = 1.0
	m.metallic_texture = orm
	m.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	m.ao_enabled = true
	m.ao_texture = orm
	m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.ao_light_affect = 0.0
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC


func _tune_materials() -> void:
	var seen := {}
	var g_wall: Texture2D = load("res://sanatorium/assets/grime_wall.png")
	var g_ceiling: Texture2D = load("res://sanatorium/assets/grime_ceiling.png")
	var g_floor: Texture2D = load("res://sanatorium/assets/grime_floor.png")
	for key in nodes:
		var mi = nodes[key]
		if not (mi is MeshInstance3D) or mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var m = mi.mesh.surface_get_material(i)
			if m == null or seen.has(m) or not (m is BaseMaterial3D):
				continue
			seen[m] = true
			var nm: String = m.resource_name
			if TEX_SET.has(nm):
				retexture(m, TEX_SET[nm])
			elif nm == "M_Atlas_Furniture":
				retexture_atlas(m)
			if nm in ["M_Atlas_Furniture", "M_Metal_Painted", "M_Metal_DarkSteel"]:
				m.metallic = 0.35
				m.metallic_specular = 0.5
			# Furniture is built from open boxes and single sheets (screens, partitions, backs that stand
			# against a wall), doors and signs from thin panels: drawn from one side only, such a part vanished
			# when seen from behind and left holes. Drawn from both sides (Godot flips the normal on the back).
			if nm in ["M_Atlas_Furniture", "M_Wood_DoorDark", "M_Atlas_Signs"]:
				m.cull_mode = BaseMaterial3D.CULL_DISABLED
			if nm in GRIME_WALL:
				# triplanar UV v = -(y * scale.y + offset.y): one texture height per storey, the bottom row at floor level
				_grime(m, g_wall, Vector3(1.0 / 12.0, 1.0 / STOREY, 1.0 / 12.0), Vector3(0.0, -FIRST_FLOOR / STOREY, 0.0))
			elif nm in GRIME_CEILING:
				_grime(m, g_ceiling, Vector3(1.0 / 10.0, 1.0, 1.0 / 10.0), Vector3.ZERO)
			elif nm in GRIME_FLOOR:
				_grime(m, g_floor, Vector3(1.0 / 10.0, 1.0, 1.0 / 10.0), Vector3.ZERO)
				_floor_mats.append(m)
			elif nm.begins_with("M_Emissive_"):
				# матовое стекло плафона намного ярче потолка вокруг — лампа видна как светящийся диск
				m.emission_energy_multiplier *= 0.8
			elif nm == "M_Glass_Clear":
				m.roughness = maxf(m.roughness, 0.22)
				if m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
					_glass_mats.append(m)
					m.albedo_color = Color(m.albedo_color.r * 0.85, m.albedo_color.g * 0.88, m.albedo_color.b * 0.8,
						maxf(m.albedo_color.a, 0.3))
	stats["materials"] = seen.size()


## Каждый этаж здания — на своём слое отрисовки (11…14), высокие общие части (лестничные марши, шахта лифта,
## фасад) — на слое 15. Лампы светят только свой этаж (lights.gd): без этого свет ламп, у которых нет тени,
## проходил сквозь перекрытия и подсвечивал стены соседних этажей там, где никакой лампы нет.
const STOREY_NODES := ["Floor1_Ground", "Floor2", "Floor3", "Floor4"]
const STOREY_BIT0 := 10
const SHARED_BIT := 14


func _assign_storey_layers() -> void:
	# марши лестниц касались стены лестничной клетки той же плоскостью — тень на стене «рябила»: на 4 мм от стены
	for nm in ["Stair1_Flights", "Stair2_Flights", "Stair3_Flights"]:
		var fl3: Node = building.find_child(nm, true, false)
		if fl3 is Node3D:
			(fl3 as Node3D).position.z += 0.004
	var inter: Node = building.find_child("Interior", true, false)
	var shared := 1 << SHARED_BIT
	var n := 0
	if inter:
		for fl in inter.get_children():
			var s: int = STOREY_NODES.find(String(fl.name))
			for gi in fl.find_children("*", "GeometryInstance3D", true, false):
				var g3: GeometryInstance3D = gi
				var box: AABB = g3.global_transform * g3.get_aabb()
				g3.layers = shared if (s < 0 or box.size.y > 3.7) else (1 << (STOREY_BIT0 + s))
				n += 1
	for gi in building.find_children("*", "GeometryInstance3D", true, false):
		if inter and inter.is_ancestor_of(gi):
			continue
		(gi as GeometryInstance3D).layers = shared
	# кабина лифта ездит между этажами — её освещает тот этаж, где игрок
	if lift and lift.cabin:
		for gi in lift.cabin.find_children("*", "GeometryInstance3D", true, false):
			(gi as GeometryInstance3D).layers = 1
	stats["storey_layered"] = n


func _build_static_colliders() -> void:
	var n := 0
	var ext: Node = node("SovietSchool_1970s")
	var targets := []
	for key in nodes:
		var nd = nodes[key]
		if not (nd is MeshInstance3D):
			continue
		for p in COLLIDE_PREFIX:
			if String(key).begins_with(p):
				targets.append(nd)
				break
	if ext:
		var stack := [ext]
		while stack.size() > 0:
			var e: Node = stack.pop_back()
			if e is MeshInstance3D:
				targets.append(e)
			stack.append_array(e.get_children())
	for mi in targets:
		if mi.mesh == null:
			continue
		var body := StaticBody3D.new()
		body.collision_layer = L_WORLD
		body.collision_mask = 0
		var cs := CollisionShape3D.new()
		cs.shape = mi.mesh.create_trimesh_shape()
		body.add_child(cs)
		mi.add_child(body)
		n += 1
	stats["trimesh_colliders"] = n


func _build_occluders_and_ranges() -> void:
	var occ := 0
	var ranged := 0
	for key in nodes:
		var mi = nodes[key]
		if not (mi is MeshInstance3D) or mi.mesh == null:
			continue
		var sk := String(key)
		if sk.begins_with("Shell_"):
			var verts := PackedVector3Array()
			var idx := PackedInt32Array()
			for s in mi.mesh.get_surface_count():
				var arr: Array = mi.mesh.surface_get_arrays(s)
				var base := verts.size()
				verts.append_array(arr[Mesh.ARRAY_VERTEX])
				var ii: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
				for k in ii:
					idx.append(base + k)
			var ao := ArrayOccluder3D.new()
			ao.set_arrays(verts, idx)
			var oi := OccluderInstance3D.new()
			oi.occluder = ao
			mi.add_child(oi)
			occ += 1
			continue
		if sk.begins_with(("Fix_")) or sk.begins_with("Shell") or sk.begins_with("Stair") or sk.begins_with("Lift"):
			continue
		# Small things and furniture are not drawn far away (occlusion by the walls hides most of them anyway).
		# They used to vanish at 12 and 32 m with a visible pop; now they are kept to 25 and 45 m and fade out
		# smoothly (Godot draws them with transparency only while they fade). Farther still cost too much on a
		# MacBook: every piece of furniture in range also draws into the moon's shadow. Up close every mesh also uses
		# Godot's automatic LODs: fewer triangles the smaller it is on screen.
		var aabb: AABB = mi.get_aabb()
		var sz: float = aabb.size.length()
		if sz < 0.45:
			mi.visibility_range_end = 25.0
			mi.visibility_range_end_margin = 5.0
			mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			ranged += 1
		elif sz < 2.6 and aabb.position.length() < 6.0:
			mi.visibility_range_end = 45.0
			mi.visibility_range_end_margin = 8.0
			mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			ranged += 1
	stats["occluders"] = occ
	stats["ranged_meshes"] = ranged


## Под вторым маршем каждой лестницы на 1-м этаже — кладовка: со стороны вестибюля у неё стенка с дверью, а со
## стороны первого марша стенки не было — из-под лестницы светилась пустота, изнанка плит и стенки. Ставим эту
## стенку: от колонны до наружной стены, снизу до подшивы марша (наклон 1:2) и площадки (2,65). Низ — бежевая
## краска, верх — побелка, тёмная полоса и плинтус, как на остальных стенах; плюс коллизия.
## Кладовка закрыта со всех четырёх сторон: в старых стенках (со стороны вестибюля, у колонны) есть щели вдоль
## марша — изнутри за каждой стороной сплошная подложка, сквозь щель видно стену, а не пустоту под лестницей.
## [z новой стенки, сторона первого марша (+1/−1 по z), x колонны, x площадки (низ марша), x наружной стены,
##  z подложки за стенкой вестибюля, сторона вестибюля]
const STAIR_CLOSETS := [[-4.97, -1.0, 31.62, 34.5, 35.94, -3.60, 1.0], [-11.23, 1.0, 4.62, 7.5, 8.94, -12.62, -1.0],
	[-11.23, 1.0, 70.38, 67.5, 66.06, -12.62, -1.0]]


func close_stair_closets() -> int:
	var flights: Node3D = node("Stair1_Flights") as Node3D
	var plaster: Material = null
	var paint: Material = null
	if flights is MeshInstance3D and (flights as MeshInstance3D).mesh:
		var fm: Mesh = (flights as MeshInstance3D).mesh
		plaster = (flights as MeshInstance3D).get_active_material(1) if fm.get_surface_count() > 1 else null
		paint = (flights as MeshInstance3D).get_active_material(2) if fm.get_surface_count() > 2 else null
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.22, 0.14, 0.09)
	dark.roughness = 0.6
	var body := StaticBody3D.new()
	body.name = "StairClosets"
	body.collision_layer = L_WORLD
	body.collision_mask = 0
	add_child(body)
	var n := 0
	for c in STAIR_CLOSETS:
		var z: float = c[0]
		var side: float = c[1]
		var xp: float = c[2]
		var xl: float = c[3]
		var xo: float = c[4]
		var y0 := FIRST_FLOOR
		var band := y0 + 1.4                               # граница краски и побелки, как на стенах
		var land := 2.65                                   # низ средней площадки
		var zb: float = c[5]
		var side_b: float = c[6]
		var top_at := func(x: float) -> float:             # низ марша: 2,96 у площадки, вверх на 0,5 м на метр
			return minf(2.96 + 0.5 * absf(xl - x), 4.3) + 0.04    # чуть заходит в марш — без щели у подшивы
		# контур стенки (x, y): от колонны по полу к наружной стене, вверх до площадки, по подшиве марша назад
		var outline := PackedVector2Array([Vector2(xp, y0), Vector2(xo, y0), Vector2(xo, land), Vector2(xl, land),
			Vector2(xl, top_at.call(xl)), Vector2(xp, top_at.call(xp))])
		for part in [[paint, y0, band], [plaster, band, 9.0]]:
			var clip := PackedVector2Array([Vector2(minf(xp, xo) - 1, part[1]), Vector2(maxf(xp, xo) + 1, part[1]),
				Vector2(maxf(xp, xo) + 1, part[2]), Vector2(minf(xp, xo) - 1, part[2])])
			for poly in Geometry2D.intersect_polygons(outline, clip):
				add_child(_wall_poly(poly, z, side, part[0] if part[0] else dark))
		# подложки изнутри: за стенкой вестибюля (весь контур), у колонны и у наружной стены (до подшивы / площадки)
		add_child(_wall_poly(outline, zb, side_b, paint if paint else dark))
		var dx: float = signf(xo - xp)
		var y_top: float = top_at.call(xp)
		for wall in [[xp + dx * 0.02, -dx, y_top], [xo - dx * 0.02, dx, land]]:
			var rect := PackedVector2Array([Vector2(z, y0), Vector2(zb, y0), Vector2(zb, wall[2]), Vector2(z, wall[2])])
			add_child(_wall_poly_x(rect, wall[0], wall[1], plaster if plaster else dark))
		# тёмная полоса по границе краски и плинтус у пола
		for strip in [[band - 0.015, band + 0.015, 0.012], [y0, y0 + 0.09, 0.018]]:
			var bx := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(absf(xo - xp), float(strip[1]) - float(strip[0]), float(strip[2]))
			bx.mesh = bm
			bx.material_override = dark
			bx.layers = 1 << STOREY_BIT0
			add_child(bx)
			bx.global_position = Vector3((xp + xo) * 0.5, (float(strip[0]) + float(strip[1])) * 0.5, z + side * float(strip[2]) * 0.5)
		_box_shape(body, Vector3(minf(xp, xo), y0, z - 0.03), Vector3(maxf(xp, xo), y0 + 1.4, z + 0.03))
		n += 1
	return n


## Плоская стенка из контура (x, y) в плоскости z; лицом в сторону side по z. UV — по метрам (как у стен здания).
func _wall_poly(poly: PackedVector2Array, z: float, side: float, mat: Material) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var idx: PackedInt32Array = Geometry2D.triangulate_polygon(poly)
	var nrm := Vector3(0, 0, side)
	for k in range(0, idx.size(), 3):
		var tri: Array = [poly[idx[k]], poly[idx[k + 1]], poly[idx[k + 2]]]
		var a := Vector3(tri[0].x, tri[0].y, z)
		var b := Vector3(tri[1].x, tri[1].y, z)
		var cc := Vector3(tri[2].x, tri[2].y, z)
		if (b - a).cross(cc - a).dot(nrm) < 0.0:            # обход — лицом к первому маршу
			var t := b
			b = cc
			cc = t
		for v in [a, b, cc]:
			st.set_normal(nrm)
			st.set_uv(Vector2(v.x, -v.y) * 0.5)
			st.add_vertex(v + nrm * 0.004)
	st.generate_tangents()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.layers = 1 << STOREY_BIT0
	return mi


## То же, но стенка поперёк — в плоскости x: контур (z, y), лицом в сторону side по x.
func _wall_poly_x(poly: PackedVector2Array, x: float, side: float, mat: Material) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var idx: PackedInt32Array = Geometry2D.triangulate_polygon(poly)
	var nrm := Vector3(side, 0, 0)
	for k in range(0, idx.size(), 3):
		var a := Vector3(x, poly[idx[k]].y, poly[idx[k]].x)
		var b := Vector3(x, poly[idx[k + 1]].y, poly[idx[k + 1]].x)
		var cc := Vector3(x, poly[idx[k + 2]].y, poly[idx[k + 2]].x)
		if (b - a).cross(cc - a).dot(nrm) < 0.0:
			var t := b
			b = cc
			cc = t
		for v in [a, b, cc]:
			st.set_normal(nrm)
			st.set_uv(Vector2(v.z, -v.y) * 0.5)
			st.add_vertex(v)
	st.generate_tangents()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.layers = 1 << STOREY_BIT0
	return mi


func _box_shape(body: Node3D, mn: Vector3, mx: Vector3) -> CollisionShape3D:
	var a: Vector3 = mn.min(mx)
	var b: Vector3 = mn.max(mx)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = (b - a).max(Vector3(0.02, 0.02, 0.02))
	cs.shape = bs
	cs.position = (a + b) * 0.5
	body.add_child(cs)
	return cs


func _build_furniture_colliders() -> void:
	var body := StaticBody3D.new()
	body.name = "FurnitureColliders"
	body.collision_layer = L_WORLD
	body.collision_mask = 0
	add_child(body)
	for b in level["boxes"]:
		var off := _moved_offset((_v3(b["min"]) + _v3(b["max"])) * 0.5)
		_box_shape(body, _v3(b["min"]) + off, _v3(b["max"]) + off)
	for b in level["rot_boxes"]:
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = _v3(b["size"])
		cs.shape = bs
		cs.position = _v3(b["center"]) + _moved_offset(_v3(b["center"]))
		cs.rotation.y = float(b["yaw"])
		body.add_child(cs)
	stats["furniture_boxes"] = body.get_child_count()


## Сдвиг коробки-коллизии вместе с мебелью, которую раздвинула separate_furniture (середина коробки — в её
## старом плане и по высоте внутри неё).
func _moved_offset(c: Vector3) -> Vector3:
	for m in moved_furniture:
		var r: Rect2 = m[0]
		if r.has_point(Vector2(c.x, c.z)) and c.y >= float(m[1]) and c.y <= float(m[2]):
			return m[3]
	return Vector3.ZERO


var _blockers: StaticBody3D


## Invisible walls where a flight of stairs starts or the floor drops away (the chair cannot use stairs).
## level.json draws each one across the whole stair well; _trim_blockers keeps only the stretches that
## really border a step or a drop, so no invisible wall stands on open floor.
func _build_blockers() -> void:
	_blockers = StaticBody3D.new()
	_blockers.name = "StairBlockers"
	_blockers.collision_layer = L_WORLD
	add_child(_blockers)
	for b in level["blockers"]:
		_box_shape(_blockers, _v3(b["min"]), _v3(b["max"]))
	stats["stair_blockers"] = _blockers.get_child_count()
	_trim_blockers.call_deferred()


func _trim_blockers() -> void:
	await get_tree().physics_frame      # the building's colliders are in the physics space now
	var space := get_world_3d().direct_space_state
	var kept := []
	for b in level["blockers"]:
		var mn := _v3(b["min"])
		var mx := _v3(b["max"])
		var along_x: bool = (mx.x - mn.x) > (mx.z - mn.z)
		var a: float = mn.x if along_x else mn.z
		var span: float = (mx.x - mn.x) if along_x else (mx.z - mn.z)
		var thin: float = (mn.z + mx.z) * 0.5 if along_x else (mn.x + mx.x) * 0.5
		var in_run := false
		var run_start := 0.0
		var n := int(ceil(span / 0.1))
		for i in n + 1:
			var s: float = a + minf(i * 0.1, span)
			var need := false
			if i < n:
				var probe := s + 0.05
				for side in [-0.3, 0.3]:
					var p := Vector3(probe, mn.y + 1.4, thin + side) if along_x else Vector3(thin + side, mn.y + 1.4, probe)
					var q := PhysicsRayQueryParameters3D.create(p, p + Vector3(0, -3.0, 0), L_WORLD, [_blockers.get_rid()])
					var hit := space.intersect_ray(q)
					if hit.is_empty() or absf(float(hit["position"].y) - mn.y) > 0.04:
						need = true
			if need and not in_run:
				in_run = true
				run_start = s
			elif not need and in_run:
				kept.append([along_x, run_start - 0.05, s + 0.05, mn, mx])
				in_run = false
		if in_run:
			kept.append([along_x, run_start - 0.05, a + span + 0.05, mn, mx])
	for c in _blockers.get_children():
		c.free()
	for k in kept:
		var mn: Vector3 = k[3]
		var mx: Vector3 = k[4]
		if k[0]:
			_box_shape(_blockers, Vector3(maxf(k[1], mn.x - 0.05), mn.y, mn.z), Vector3(minf(k[2], mx.x + 0.05), mx.y, mx.z))
		else:
			_box_shape(_blockers, Vector3(mn.x, mn.y, maxf(k[1], mn.z - 0.05)), Vector3(mx.x, mx.y, minf(k[2], mx.z + 0.05)))
	stats["stair_blockers"] = _blockers.get_child_count()


## Порожки во всех дверных проёмах: под стеной в проёме у здания нет пола — в щель у порога был виден
## нижний этаж. Деревянный порожек (как в советских больницах) на полу проёма, чуть шире двери и стены.
func _build_thresholds() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = load("res://sanatorium/assets/tex/door_albedo.jpg")
	mat.albedo_color = Color(0.72, 0.68, 0.64)
	mat.roughness = 0.55
	mat.uv1_scale = Vector3(0.4, 0.1, 1.0)
	var n := 0
	for d in level["doors"]:
		var hinge: Vector3 = _v3(d["hinge"])
		var w: float = float(d["width"])
		var b := Basis(Vector3.UP, float(d["yaw"]))
		var storey: int = clampi(roundi((hinge.y - FIRST_FLOOR) / STOREY), 0, 3)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(w + 0.08, 0.016, 0.38)
		mi.mesh = bm
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.layers = 1 << (STOREY_BIT0 + storey)
		add_child(mi)
		# створка — вдоль +X от петли, стена — в сторону −Z створки: порожек по центру проёма
		var floor_y: float = FIRST_FLOOR + storey * STOREY
		var p: Vector3 = hinge + b * Vector3(w * 0.5, 0.0, -0.1)
		mi.global_transform = Transform3D(b, Vector3(p.x, floor_y + 0.002, p.z))   # верх — на 1 см выше пола
		n += 1
	stats["thresholds"] = n


func _build_doors() -> void:
	var holder := Node3D.new()
	holder.name = "Doors"
	add_child(holder)
	var groups := {}
	for d in level["doors"]:
		var g = groups.get(d["group"])
		if g == null:
			g = DoorGroup.new()
			g.game = self
			holder.add_child(g)
			groups[d["group"]] = g
			door_groups.append(g)
		g.add_leaf(d, node(d["name"]))
	var opened := 0
	for g in door_groups:
		g.finish_setup()
		# the building is half abandoned: some doors were left ajar
		if not g.locked and not g.ext and rng.randf() < 0.14:
			g.set_angle(rng.randf_range(12.0, 75.0))
			opened += 1
	stats["doors"] = door_groups.size()
	stats["doors_ajar"] = opened


func _build_switches() -> void:
	var n := 0
	for s in level["switches"]:
		var sw = Switch.new()
		sw.game = self
		sw.room = s["room"]
		add_child(sw)
		sw.global_position = _v3(s["pos"])
		n += 1
	stats["switches"] = n


## On a Retina Mac the 1280x720 window from project.godot opens at half size: make it about
## 80 % of the screen instead (the UI scales with it, see window/stretch in project.godot).
func _fit_window_macos() -> void:
	if not OS.has_feature("macos") or DisplayServer.get_name() == "headless":
		return
	var w := get_window()
	w.title = "Санаторий"   # the Mac bundle is named "Sanatorium" (project.godot config/name.macos)
	if w.mode != Window.MODE_WINDOWED:
		return
	var area: Rect2i = DisplayServer.screen_get_usable_rect(w.current_screen)
	var width := int(min(area.size.x * 0.8, area.size.y * 0.8 * 16.0 / 9.0))
	w.size = Vector2i(width, int(width * 9.0 / 16.0))
	w.position = area.position + (area.size - w.size) / 2


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("quality") and quality:
		pass                                       # графика одна — «Средняя»
		return
	if event.is_action_pressed("fps_limit") and quality:
		quality.toggle_fps_limit()
		return
	if event.is_action_pressed("fullscreen"):
		var w := get_window()
		w.mode = Window.MODE_WINDOWED if w.mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN
