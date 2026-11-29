extends Node3D
## Пролог «The Last Shake» (акт 1, начало): старый ЛиАЗ едет по лесной дороге в густом сером тумане предгорий.
## Коляска Азиза стоит на задней площадке (в автобусе её не двигать), свет в салоне выключен; мышью смотришь
## по сторонам, навести взгляд на маму (Дилором) и нажать E — разговор. Остановка «Санаторий «Оромгох»» → темнота → остановка снаружи, автобус уезжает →
## по лесной тропинке за мамой в сумерках (F — фонарик) → вверх по пандусу (коляска едет по маршруту
## resources/world/entrance_route.json, W/S) → E — открыть входную дверь → заехать в тамбур → дверь закрывается
## за мамой → санаторий (main.tscn) продолжается с того же места в тамбуре.
## Лес, земля и дорога — из forest_drive (scripts/, scenes/, resources/world/); место санатория и тропинку
## подготовил tools/godot_assets/prepare_world.py (resources/world/story_site.json).

const Bus = preload("res://intro/bus.gd")
const Audio = preload("res://intro/audio.gd")
const StoryUI = preload("res://story/story_ui.gd")
const Actor = preload("res://story/actor.gd")
const Props = preload("res://story/props.gd")
const ChairModel = preload("res://story/chair_model.gd")
const ChairDrive = preload("res://story/chair_drive.gd")
const EntranceDoor = preload("res://story/entrance_door.gd")

const RIDE_DISTANCE := 1900.0       # метров до остановки (~2,5 минуты)
const CRUISE := 12.5                # м/с
const ACCEL := 0.8
const DECEL := 0.95
const LAT_ACC := 1.4                # боковое ускорение в поворотах
const LANE := 1.85                  # правая полоса (в forest_drive «плюс» — вправо по ходу)
const STOP_LANE := 2.85             # у остановки прижимается к обочине
const FAST := 6.0                   # Tab — перемотка поездки
const PATH_HALF := 1.6             # по лесной тропинке можно отъехать от середины на 1,6 м
const EYE := Vector3(0.0, 1.19, 0.20)
const MOUSE_SENS := 0.0022
const MOM_IN_BUS := Vector3(0.28, 0.8, 3.9)     # Дилором стоит справа от Азиза (руки опущены), смотрит в окно
const HERO_IN_BUS := Vector3(-0.6, 0.8, 3.85)   # задняя площадка, лицом вперёд по ходу, окно слева
# вход в санаторий (координаты здания, как в sanatorium/assets/level.json)
const DOOR_STOP_X := 26.75                      # пока дверь закрыта, центр коляски — не дальше
const DOOR_POINT := Vector3(27.55, 1.2, 4.27)   # середина входной двери «А»
const MOM_DOOR := Vector3(26.55, 1.2, 2.95)     # мама ждёт сбоку от двери
const MOM_INSIDE := [Vector3(26.95, 1.2, 3.95), Vector3(27.75, 1.2, 4.0), Vector3(28.2, 1.2, 3.25)]
const KEEP_ROOMS := ["Room_EB_VEST_Entrancevestibule", "Room_EB_HALL_Receptionhallandwaitingarea"]
# плафоны тамбура и вестибюля (как в игре здания: plafond 70 → 70/44 × 0.5)
const VEST_LAMPS := [Vector3(28.775, 4.0, 10.26), Vector3(28.775, 4.0, 7.62), Vector3(28.775, 4.0, 4.98),
	Vector3(28.775, 4.0, 2.34), Vector3(31.33, 4.0, 8.125), Vector3(31.33, 4.0, 4.875), Vector3(31.33, 4.0, 1.625),
	Vector3(28.735, 4.0, 0.45)]

@onready var terrain: TerrainSystem = $Terrain
@onready var road: RoadBuilder = $Road
@onready var forest: ForestGenerator = $Forest

var site: Dictionary
var path: Array = []              # Vector3, через ~1 м
var path_cum: Array = []
var env: Environment
var sun: DirectionalLight3D
var sky_mat: ProceduralSkyMaterial
var bus
var audio
var ui                            # story/story_ui.gd
var mom                           # story/actor.gd
var hero: Node3D                  # коляска с героем (в салоне — ребёнок кузова, снаружи — мира)
var head: Node3D
var cam: Camera3D
var torch: SpotLight3D
var building: Node3D
var phase := "load"
var s := 0.0
var v := 0.0
var s_stop := 0.0
var s_start := 0.0
var time := 0.0
var day := 0.0                    # 0 — пасмурный день, 1 — ночь
var look_yaw := 0.0
var look_pitch := -0.05
var walk_s := 0.0                 # где герой на тропинке (м от остановки)
var mom_s := 0.0
var talked := false
var talking := false
var mom_speaking := false         # пока мама говорит — анимация разговора, иначе спокойная стойка
var _skip := false
var _bus_away := false
var _bus_v := 0.0
var _events := {}
var _event_busy := false
var chair_model
var _drone: AudioStreamPlayer
var _chair_motor: AudioStreamPlayer      # те же звуки коляски, что в здании (мотор и колёса)
var _chair_wheels: AudioStreamPlayer
var _mom_hold := false
var site_xf: Transform3D          # координаты здания → мир
var forest_count := 0             # сколько точек в лесной тропинке (дальше — маршрут к двери)
var forest_end_s := 0.0
var door_stop_s := 0.0
var mom_stop_s := 0.0             # тут мама сходит с маршрута к своему месту у двери
var guided := false               # уже не лесная тропинка, а маршрут к двери (пандус)
var drive_model                   # story/chair_drive.gd — та же езда, что в здании
var path_half: Array = []         # насколько можно отъехать от середины маршрута в каждой точке, м
var entrance                      # story/entrance_door.gd
var door_open := false
var _door_busy := false
var _preload := false
var _mom_aside := false
var _mom_v := 0.0                 # скорость мамы по тропинке (плавная)
var _mom_still := 0.0
var pharmacy := false             # глава 5: ночью из санатория в аптеку (дом через дорогу от остановки) и назад
var pre_s := 0.0                   # глава 5: столько метров пути — от прилавка аптеки до остановки
var house: Node3D                  # дом с аптекой у остановки (модель автора: props/pharmacy_house.glb)
var pharmacist                     # story/actor.gd — провизор за прилавком (если есть своя модель)
var _house_anim: AnimationPlayer
var _house_door_open := false
var has_pills := false
var kiosk_point := Vector3.ZERO   # окошко киоска (мир)
var dawn := 0.0                   # глава 5, путь назад от аптеки: 0 — ночь, 1 — солнце взошло
var _dawn_from := -1.0            # где на тропинке купил таблетку (м) — от этого места начинается рассвет


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF    # всё здесь движется в _process
	GameState.set_fade(1.0)
	ui = StoryUI.new()
	add_child(ui)
	ui.line_skipped.connect(_on_skip)
	add_child(load("res://story/pause_menu.gd").new())   # Esc — пауза (общая для всей игры)
	GameState.set_loading(true, "Загрузка леса…")
	await get_tree().process_frame
	await get_tree().process_frame
	pharmacy = GameState.checkpoint == "pharmacy_out"
	_build_world()
	_build_bus()
	_build_hero()
	_build_mom()
	_build_stop()
	_build_building()
	audio = Audio.new()
	add_child(audio)
	_chair_motor = _chair_loop("motor_loop")
	_chair_wheels = _chair_loop("wheels_loop")
	_drone = AudioStreamPlayer.new()
	var ds: AudioStreamWAV = (load("res://story/sfx/drone_low.wav") as AudioStreamWAV).duplicate()
	ds.loop_mode = AudioStreamWAV.LOOP_FORWARD
	ds.loop_end = int(ds.get_length() * ds.mix_rate)
	_drone.stream = ds
	_drone.volume_db = -60.0
	add_child(_drone)
	_drone.play()
	_apply_graphics(GraphicsSettings.settings)
	GraphicsSettings.changed.connect(_apply_graphics)
	_update_globals()
	terrain.update_lods(cam.global_position, true)
	forest.lod_manager.update_now(cam)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if pharmacy:
		_start_pharmacy()
		return
	phase = "ride"
	_ride_story()


func _on_skip() -> void:
	_skip = true


# ================================================================================ мир
func _build_world() -> void:
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://resources/world/world.json"))
	terrain.load_world(meta)
	road.build(JSON.parse_string(FileAccess.get_file_as_string(str(meta["road"]))))
	forest.build(meta, terrain)
	site = JSON.parse_string(FileAccess.get_file_as_string("res://resources/world/story_site.json"))
	# глава 5: путь начинается у прилавка аптеки в доме через дорогу — дверь, пандус, тротуар, дорога, остановка
	if pharmacy and site.has("house"):
		var hr: Array = site["house"]["route"]
		for k in hr.size():
			var q: Array = hr[k]
			path.append(Vector3(float(q[0]), float(q[1]), float(q[2])))
			path_half.append(0.75 if k <= 3 else (0.85 if k <= 6 else 1.8))
	for p in site["path"]:
		path.append(Vector3(float(p[0]), float(p[1]), float(p[2])))
		if path_half.size() < path.size():
			path_half.append(PATH_HALF)
	forest_count = path.size()
	var b: Dictionary = site["building"]
	site_xf = Transform3D(Basis(Vector3.UP, float(b["yaw"])), Vector3(float(b["origin"][0]), float(b["origin"][1]), float(b["origin"][2])))
	# дальше тропинка продолжается маршрутом коляски: вдоль пандуса, вверх с разворотом, к двери и в тамбур
	var route: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://resources/world/entrance_route.json"))
	if route is Dictionary:
		for q in route["points"]:
			var w: Vector3 = site_xf * Vector3(float(q[0]), float(q[1]), float(q[2]))
			if int(q[3]) == 1:
				w.y = terrain.height_at(w.x, w.z)
			if w.distance_to(path[-1]) > 0.05:
				path.append(w)
				path_half.append(_route_half(Vector3(float(q[0]), float(q[1]), float(q[2])), int(q[3]) == 1))
	var acc := 0.0
	path_cum.append(0.0)
	for i in range(1, path.size()):
		acc += (path[i] - path[i - 1]).length()
		path_cum.append(acc)
	forest_end_s = path_cum[forest_count - 1]
	if pharmacy and site.has("house"):
		pre_s = path_cum[site["house"]["route"].size()]          # длина пути от прилавка до остановки
	door_stop_s = path_cum[-1]
	mom_stop_s = path_cum[-1]
	var inv: Transform3D = site_xf.affine_inverse()
	for i in range(path.size() - 1, forest_count - 1, -1):
		var lp: Vector3 = inv * (path[i] as Vector3)
		if lp.y > 1.0 and lp.x >= DOOR_STOP_X:
			door_stop_s = path_cum[i]
		if lp.y > 1.0 and lp.x >= 24.6:
			mom_stop_s = path_cum[i]
	s_stop = float(site["stop"]["s"]) - 1.5
	s_start = fposmod(s_stop - RIDE_DISTANCE, road.length)
	s = s_start
	# небо, туман, солнце: основа — настройки леса forest_drive (main.tscn), но пасмурно, сырой туман
	# предгорий, вечер переходит в ночь. Туман «по глубине» начинается в 10 м — в салоне воздух чистый.
	sky_mat = ProceduralSkyMaterial.new()
	sky_mat.sky_curve = 0.11
	sky_mat.ground_curve = 0.05
	sky_mat.sun_curve = 0.06
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 1.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.ssao_enabled = true
	env.ssao_radius = 1.4
	env.ssao_intensity = 1.8
	env.ssao_power = 1.4
	env.ssao_detail = 0.6
	env.ssao_horizon = 0.06
	env.ssao_light_affect = 0.0
	env.ssao_ao_channel_affect = 0.35
	env.ssil_enabled = true
	env.ssil_radius = 4.0
	env.ssil_intensity = 0.5
	env.glow_enabled = true
	env.glow_intensity = 0.28
	env.glow_strength = 0.9
	env.glow_bloom = 0.03
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.glow_hdr_threshold = 1.1
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_curve = 1.5
	env.fog_sky_affect = 1.0
	env.fog_sun_scatter = 0.0                  # без светлого пятна вокруг солнца в тумане
	env.fog_aerial_perspective = 0.4
	env.fog_height = -3.0
	env.fog_height_density = 0.04
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.008
	env.volumetric_fog_albedo = Color(0.9, 0.92, 0.93)
	env.volumetric_fog_anisotropy = 0.15
	env.volumetric_fog_length = 90.0
	env.volumetric_fog_detail_spread = 1.6
	env.volumetric_fog_ambient_inject = 0.12
	env.volumetric_fog_sky_affect = 0.0
	env.volumetric_fog_temporal_reprojection_enabled = true
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.08
	# цвет: тени — в холодный зелёно-серый, света — в старую бумагу (как плёнка 70-х)
	var grade := Gradient.new()
	grade.set_color(0, Color(0.0, 0.015, 0.02))
	grade.set_color(1, Color(1.0, 0.97, 0.9))
	grade.add_point(0.45, Color(0.42, 0.45, 0.44))
	var lut := GradientTexture1D.new()
	lut.gradient = grade
	lut.width = 256
	env.adjustment_color_correction = lut
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	sun.shadow_blur = 2.0
	sun.directional_shadow_max_distance = 90.0
	sun.directional_shadow_blend_splits = true
	sun.light_angular_distance = 2.5          # пасмурно: мягкие расплывчатые тени
	# пасмурно: самого диска солнца (и луны) на небе нет — иначе сквозь туман в окне автобуса висит белый круг
	sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	sun.light_specular = 0.35                 # без яркой полосы-блика на рамах окон
	sun.light_volumetric_fog_energy = 0.35
	add_child(sun)
	forest.lod_manager.sun_light = sun
	set_day(0.0)


## Ширина коридора маршрута (координаты здания): марши пандуса узкие — между бортиками 1,4 м, коляска 0,72 м.
func _route_half(lp: Vector3, ground: bool) -> float:
	if ground:
		return 0.8
	if lp.x > 27.15 and lp.x < 27.95:
		return 0.12                                    # дверной проём
	if lp.x >= 27.95:
		return 0.4                                     # тамбур
	if lp.y > 1.15 and lp.x > 22.0:
		return 0.7                                     # площадка у входа
	if lp.x < 10.3:
		return 0.5                                     # средняя площадка (разворот)
	return 0.3                                         # марш пандуса


# время: [t, высота солнца/луны °, цвет света, сила, верх неба, горизонт, туман, конец тумана м, рассеянный, насыщенность]
const DAY_KEYS := [
	[0.0, 17.0, Color(1.0, 0.95, 0.88), 1.35, Color(0.5, 0.55, 0.6), Color(0.74, 0.76, 0.76), Color(0.66, 0.69, 0.7), 240.0, 1.15, 0.78],
	[0.38, 7.0, Color(1.0, 0.74, 0.5), 1.15, Color(0.44, 0.47, 0.55), Color(0.8, 0.66, 0.56), Color(0.64, 0.58, 0.54), 190.0, 1.1, 0.75],
	[0.6, 3.0, Color(1.0, 0.58, 0.4), 0.65, Color(0.40, 0.44, 0.56), Color(0.74, 0.6, 0.55), Color(0.56, 0.51, 0.5), 125.0, 0.9, 0.68],
	# по лесу темнеет постепенно: синие сумерки — и к дверям санатория уже ночь, такая же, как в окнах внутри
	# (свет — луна в тумане, дальше нескольких метров — только с фонарём). Небо почти целиком закрыто туманом
	# (fog_sky_affect), поэтому его цвет задаёт в основном цвет тумана.
	[0.8, 25.0, Color(0.66, 0.74, 0.9), 0.24, Color(0.2, 0.24, 0.36), Color(0.38, 0.39, 0.47), Color(0.3, 0.32, 0.4), 100.0, 0.5, 0.68],
	NIGHT_KEY,
]
## Ночь — одна на весь сюжет: у санатория в начале, по пути в аптеку и первая точка рассвета (DAWN_KEYS).
const NIGHT_KEY := [1.0, 32.0, Color(0.62, 0.7, 0.9), 0.12, Color(0.018, 0.022, 0.04), Color(0.045, 0.05, 0.075),
	Color(0.045, 0.05, 0.07), 80.0, 0.2, 0.55]


## 0 — пасмурный серый день в тумане, 0.38 — вечер у остановки, 1 — глубокие сумерки у санатория (свет — луна).
func set_day(t: float) -> void:
	day = clampf(t, 0.0, 1.0)
	var i: int = 1
	while i < DAY_KEYS.size() - 1 and day > float(DAY_KEYS[i][0]):
		i += 1
	var a: Array = DAY_KEYS[i - 1]
	var b: Array = DAY_KEYS[i]
	var k: float = clampf((day - float(a[0])) / maxf(float(b[0]) - float(a[0]), 0.0001), 0.0, 1.0)
	var moon: bool = day > 0.7
	var az: float = 150.0 if moon else -40.0
	sun.rotation_degrees = Vector3(-lerpf(float(a[1]), float(b[1]), k), az, 0.0)
	sun.light_color = (a[2] as Color).lerp(b[2], k)
	# солнце сменяется луной в сумерках, когда свет почти пропал (без скачка теней)
	sun.light_energy = lerpf(float(a[3]), float(b[3]), k) * clampf(absf(day - 0.7) / 0.05, 0.0, 1.0)
	sun.visible = sun.light_energy > 0.01
	var top: Color = (a[4] as Color).lerp(b[4], k)
	var hor: Color = (a[5] as Color).lerp(b[5], k)
	sky_mat.sky_top_color = top
	sky_mat.sky_horizon_color = hor
	sky_mat.ground_horizon_color = hor.darkened(0.15)
	sky_mat.ground_bottom_color = hor.darkened(0.6)
	sky_mat.sun_angle_max = 35.0 if not moon else 3.0
	env.fog_light_color = (a[6] as Color).lerp(b[6], k)
	# в автобусе (днём) лес за окном виден дальше и светлее; к вечеру туман гуще
	var ride: float = 1.0 - smoothstep(0.3, 0.6, day)
	env.fog_depth_begin = lerpf(10.0, 18.0, ride)
	env.volumetric_fog_density = lerpf(0.008, 0.0045, ride)
	env.fog_depth_end = lerpf(float(a[7]), float(b[7]), k)
	env.fog_density = 0.94
	env.ambient_light_energy = lerpf(float(a[8]), float(b[8]), k)
	env.adjustment_saturation = lerpf(float(a[9]), float(b[9]), k)
	env.volumetric_fog_albedo = Color(0.9, 0.92, 0.93).lerp(Color(0.3, 0.32, 0.38), smoothstep(0.5, 1.0, day))
	# сумерки: небо и дымка ещё светятся (иначе туман и цветокоррекция делают небо почти чёрным);
	# к ночи свечение гаснет — у здания темно, как в окнах изнутри
	var dusk: float = smoothstep(0.5, 0.9, day)
	var night: float = smoothstep(0.85, 1.0, day)
	sky_mat.energy_multiplier = lerpf(1.0 + 0.9 * dusk, 0.9, night)
	env.fog_light_energy = lerpf(1.0 + 1.15 * dusk, 1.0, night)
	env.volumetric_fog_ambient_inject = lerpf(lerpf(0.12, 0.8, dusk), 0.4, night)
	env.volumetric_fog_emission = Color(0.36, 0.4, 0.48)               # дымка светится, как в лунном тумане
	env.volumetric_fog_emission_energy = lerpf(0.55 * dusk, 0.04, night)   # ночью туман сам не светится


# Рассвет по пути назад от аптеки — по настоящим стадиям сумерек. [t, высота источника °, цвет, сила, верх неба,
# горизонт, туман, конец тумана м, рассеянный, насыщенность].
#   ночь (солнце ниже −18°): небо почти чёрное, чуть синее у горизонта; туман тёмный и сам не светится;
#   астрономические и навигационные сумерки (−18…−6°): небо густо-синее, над головой темнее, чем у горизонта,
#     земля всё ещё тёмная — без фонаря не видно;
#   гражданские сумерки (−6…0°): небо синее, горизонт со стороны солнца розово-оранжевый, земля различима;
#   восход (~2000 K) и «золотой час» (~3000 K, 5–10°). Небо светлеет вместе с землёй: оно не бывает белым,
#   пока вокруг темно. Освещённость земли: ~0,1 лк (луна) → ~3 лк (конец гражданских сумерек) → ~400 лк.
const DAWN_KEYS := [
	[0.0, 32.0, Color(0.62, 0.7, 0.9), 0.12, Color(0.018, 0.022, 0.04), Color(0.045, 0.05, 0.075), Color(0.045, 0.05, 0.07), 80.0, 0.2, 0.55],
	[0.25, 30.0, Color(0.6, 0.7, 0.95), 0.08, Color(0.022, 0.032, 0.075), Color(0.065, 0.075, 0.12), Color(0.055, 0.065, 0.095), 90.0, 0.22, 0.6],
	[0.45, 28.0, Color(0.6, 0.7, 0.95), 0.03, Color(0.045, 0.085, 0.21), Color(0.2, 0.18, 0.27), Color(0.11, 0.12, 0.18), 110.0, 0.32, 0.68],
	[0.62, -2.0, Color(1.0, 0.5, 0.3), 0.0, Color(0.11, 0.21, 0.47), Color(0.72, 0.46, 0.38), Color(0.28, 0.29, 0.36), 150.0, 0.55, 0.78],
	[0.78, 1.5, Color(1.0, 0.56, 0.32), 0.9, Color(0.24, 0.4, 0.7), Color(1.0, 0.66, 0.42), Color(0.66, 0.58, 0.52), 190.0, 0.75, 0.84],
	[1.0, 7.0, Color(1.0, 0.72, 0.48), 2.2, Color(0.4, 0.56, 0.8), Color(1.0, 0.8, 0.6), Color(0.96, 0.8, 0.64), 240.0, 0.85, 0.9],
]


## Рассвет: d 0…1. Луна гаснет в синем часе, солнце встаёт с той стороны, откуда утром светит в окна палат
## (game.gd set_morning), — когда свет почти пропал, источник меняет направление (без скачка теней).
func set_dawn(d: float) -> void:
	dawn = clampf(d, 0.0, 1.0)
	var i: int = 1
	while i < DAWN_KEYS.size() - 1 and dawn > float(DAWN_KEYS[i][0]):
		i += 1
	var a: Array = DAWN_KEYS[i - 1]
	var b: Array = DAWN_KEYS[i]
	var k: float = clampf((dawn - float(a[0])) / maxf(float(b[0]) - float(a[0]), 0.0001), 0.0, 1.0)
	var elev: float = lerpf(float(a[1]), float(b[1]), k)
	var is_sun: bool = dawn >= 0.62
	if is_sun:
		var sd: Vector3 = site_xf.basis * Vector3(-0.5, 0.0, -1.0)      # куда светит утреннее солнце (по земле)
		sd.y = 0.0
		sd = sd.normalized()
		var dir: Vector3 = (sd * cos(deg_to_rad(maxf(elev, 0.5))) + Vector3.DOWN * sin(deg_to_rad(maxf(elev, 0.5)))).normalized()
		sun.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP), sun.global_transform.origin)
	else:
		sun.rotation_degrees = Vector3(-elev, 150.0, 0.0)
	sun.light_color = (a[2] as Color).lerp(b[2], k)
	sun.light_energy = lerpf(float(a[3]), float(b[3]), k) * clampf(absf(dawn - 0.62) / 0.05, 0.0, 1.0)
	sun.visible = sun.light_energy > 0.01
	var top: Color = (a[4] as Color).lerp(b[4], k)
	var hor: Color = (a[5] as Color).lerp(b[5], k)
	sky_mat.sky_top_color = top
	sky_mat.sky_horizon_color = hor
	sky_mat.ground_horizon_color = hor.darkened(0.2)
	sky_mat.ground_bottom_color = hor.darkened(0.6)
	sky_mat.sun_angle_max = 35.0 if is_sun else 3.0
	# восходящее солнце видно на небе (диск и свечение вокруг), ночью луна на небе не рисуется
	sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_AND_SKY if is_sun else DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	env.fog_light_color = (a[6] as Color).lerp(b[6], k)
	env.fog_depth_end = lerpf(float(a[7]), float(b[7]), k)
	env.ambient_light_energy = lerpf(float(a[8]), float(b[8]), k)
	env.adjustment_saturation = lerpf(float(a[9]), float(b[9]), k)
	# небо светлеет вместе с землёй (без своего «свечения»); туман закрывает небо ночью, к утру редеет —
	# видно, что над головой небо темнее и синее, чем у горизонта
	sky_mat.energy_multiplier = lerpf(0.9, 1.15, smoothstep(0.0, 0.8, dawn))
	env.fog_sky_affect = lerpf(1.0, 0.35, smoothstep(0.2, 0.75, dawn))
	env.fog_light_energy = 1.0
	env.volumetric_fog_ambient_inject = lerpf(0.4, 0.35, dawn)
	env.volumetric_fog_emission_energy = 0.04 * (1.0 - smoothstep(0.2, 0.6, dawn))   # ночной туман сам не светится
	env.volumetric_fog_albedo = Color(0.3, 0.32, 0.38).lerp(Color(0.92, 0.88, 0.84), smoothstep(0.4, 1.0, dawn))
	env.fog_sun_scatter = 0.55 * smoothstep(0.6, 1.0, dawn)            # дымка светится в стороне низкого солнца


func _apply_graphics(st: Dictionary) -> void:
	env.ssao_enabled = st["ssao"]
	env.ssil_enabled = st["ssil"]
	env.glow_enabled = st["glow"]
	env.volumetric_fog_enabled = st["volumetric_fog"]
	sun.directional_shadow_max_distance = minf(float(st["shadow_distance"]), 90.0)
	RenderingServer.global_shader_parameter_set("far_shadow", Vector2(float(st["shadow_distance"]) * 0.75, float(st["shadow_distance"]) * 0.98))
	RenderingServer.global_shader_parameter_set("shadow_coarse", bool(st["shadow_coarse"]))
	if cam:
		cam.far = minf(float(st["far_plane"]), 700.0)
	terrain.lod_scale = st["terrain_lod_scale"]
	terrain.near_chunk_shadows = int(st["preset"]) >= GraphicsSettings.Preset.HIGH
	for c in terrain.chunks:
		c["lod"] = -1
	if cam:
		terrain.update_lods(cam.global_position, true)
	(terrain.material as ShaderMaterial).set_shader_parameter("anti_tiling", st["terrain_anti_tiling"])
	forest.configure(st)


func _update_globals() -> void:
	RenderingServer.global_shader_parameter_set("main_camera_pos", cam.global_position)
	RenderingServer.global_shader_parameter_set("wind", Vector4(0.8, 0.6, 0.45, 1.0))
	RenderingServer.global_shader_parameter_set("wetness", 0.35)


# ================================================================================ автобус, люди
func _build_bus() -> void:
	bus = Bus.new()
	add_child(bus)
	bus.build()
	var res: Resource = load("res://intro/assets/models/bus.glb")
	if res is PackedScene:
		bus.use_model(res)
	bus.set_led("107  Санаторий «Оромгох»")
	if bus.stop_button:
		bus.stop_button.visible = false
	# в салоне нет тумана (объёмный туман вычитается коробкой по размеру кузова)
	var clear := FogVolume.new()
	clear.size = Vector3(2.5, 2.6, 10.6)
	clear.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
	var fm := FogMaterial.new()
	fm.density = -1.0
	clear.material = fm
	bus.body.add_child(clear)
	clear.position = Vector3(0, 1.9, 0)
	# свет в салоне свой: рассеянный — тусклый, холодный (не как на улице), без отражений неба
	var probe := ReflectionProbe.new()
	probe.size = Vector3(2.5, 2.7, 10.6)
	probe.interior = true
	probe.box_projection = true
	probe.ambient_mode = ReflectionProbe.AMBIENT_COLOR
	probe.ambient_color = Color(0.6, 0.64, 0.68)
	probe.ambient_color_energy = 0.42             # свет только из окон: салон чуть темнее улицы
	probe.intensity = 0.0                         # без отражений из пробы (в стекле не было бы белого круга)
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	bus.body.add_child(probe)
	probe.position = Vector3(0, 1.9, 0)
	# плафоны выключены: днём в салоне светло только от окон, туман за окном виден лучше
	for l in bus.body.get_children():
		if l is OmniLight3D:
			(l as OmniLight3D).visible = false
	# стёкла без зеркального пятна: иначе в форточке висит белый круг (отражение светлого неба)
	for mi in bus.body.find_children("Glass_*", "MeshInstance3D", true, false):
		var gm: MeshInstance3D = mi
		for si in gm.mesh.get_surface_count():
			var gmat: Material = gm.get_active_material(si)
			if gmat is BaseMaterial3D:
				var g2: BaseMaterial3D = (gmat as BaseMaterial3D).duplicate()
				g2.metallic_texture = null
				g2.roughness_texture = null
				g2.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED   # просто лёгкий оттенок, без бликов
				g2.albedo_color = Color(0.5, 0.58, 0.56, 0.12)
				gm.set_surface_override_material(si, g2)
	# …и сами плафоны не светятся (иначе их белый круг отражается в стекле окна)
	for mi in bus.body.find_children("*Plafond*", "MeshInstance3D", true, false):
		var m3: MeshInstance3D = mi
		for si in m3.mesh.get_surface_count():
			var mat: Material = m3.get_active_material(si)
			if mat is BaseMaterial3D:
				var off: BaseMaterial3D = (mat as BaseMaterial3D).duplicate()
				off.emission_enabled = false
				off.albedo_color = off.albedo_color.darkened(0.25)
				m3.set_surface_override_material(si, off)
	_place_bus(0.0)
	for pair in [["driver", "anchor_driver"], ["grandma_scarf", "seat_13_w_r"], ["man_newspaper", "seat_11_a"],
			["mother_baby", "seat_19_s"]]:
		var p: String = "res://intro/assets/models/people/%s.glb" % pair[0]
		if not bus.anchor_xf.has(pair[1]) or not ResourceLoader.exists(p):
			continue
		var m: Node3D = (load(p) as PackedScene).instantiate()
		bus.body.add_child(m)
		m.transform = bus.anchor_xf[pair[1]]


func _road_xf(dist: float, lateral: float) -> Transform3D:
	var xf: Transform3D = road.sample(dist, 0.0)
	xf.origin += xf.basis.x.normalized() * lateral
	xf.origin.y = road.sample(dist, lateral).origin.y
	return xf


func _lane_at(dist: float) -> float:
	var d: float = s_stop - dist
	if d < -400.0:
		d += road.length
	return lerpf(LANE, STOP_LANE, clampf(1.0 - absf(d) / 60.0, 0.0, 1.0)) if phase != "away" else LANE


func _place_bus(dt: float) -> void:
	var xf: Transform3D = _road_xf(s, _lane_at(s))
	bus.global_transform = xf
	var ahead: Transform3D = road.sample(s + 6.0, 0.0)
	var behind: Transform3D = road.sample(s - 6.0, 0.0)
	var turn: float = (-behind.basis.z).signed_angle_to(-ahead.basis.z, Vector3.UP) / 12.0
	bus.update(dt, v, 0.0, -turn, time)


func _curvature(dist: float) -> float:
	var a: Vector3 = -road.sample(dist - 8.0, 0.0).basis.z
	var b: Vector3 = -road.sample(dist + 8.0, 0.0).basis.z
	return absf(a.signed_angle_to(b, Vector3.UP)) / 16.0


func _build_hero() -> void:
	hero = Node3D.new()
	hero.name = "Hero"
	bus.body.add_child(hero)
	hero.position = HERO_IN_BUS
	hero.rotation.y = 0.0                            # лицом вперёд по ходу автобуса; левое окно — слева, мама — справа
	# своя коляска (джойстик наклоняется при езде); тени не отбрасывает — иначе рука закрывает луч фонаря
	drive_model = ChairDrive.new()
	chair_model = ChairModel.new()
	chair_model.build(hero)
	head = Node3D.new()
	head.position = EYE
	hero.add_child(head)
	cam = Camera3D.new()
	cam.fov = 72.0
	cam.near = 0.05
	cam.far = 700.0
	head.add_child(cam)
	cam.make_current()
	torch = SpotLight3D.new()
	torch.light_color = Color(1.0, 0.9, 0.74)
	torch.light_energy = 28.0
	torch.spot_range = 32.0
	torch.spot_angle = 24.0
	torch.spot_angle_attenuation = 0.8
	torch.light_volumetric_fog_energy = 1.2
	torch.light_specular = 0.4
	torch.shadow_enabled = true
	torch.shadow_bias = 0.05
	torch.rotation.x = -0.14                     # чуть вниз — на тропинку
	torch.visible = false
	torch.position = Vector3(0.18, -0.25, -0.1)
	cam.add_child(torch)


func _build_mom() -> void:
	mom = Actor.new()
	mom.name = "Dilorom"
	bus.body.add_child(mom)
	mom.setup("res://characters/mom.glb")
	mom.position = MOM_IN_BUS
	mom.set_yaw(PI * 0.5)                             # тоже смотрит в окно
	mom.play("idle_loop")


# ================================================================================ остановка и санаторий
func _build_stop() -> void:
	var xf: Transform3D = _road_xf(float(site["stop"]["s"]) + 7.0, 6.2)
	var root := Node3D.new()
	root.name = "BusStop"
	add_child(root)
	root.global_transform = Transform3D(Basis(Vector3.UP, atan2(xf.basis.x.x, xf.basis.x.z) - PI * 0.5), xf.origin)
	var stop_model := "res://sanatorium/models/prologue_bus_stop.glb"
	if ResourceLoader.exists(stop_model):
		var m := Props.glb(stop_model, 1.0)              # своя модель: задняя стена с мозаикой — к +X
		root.add_child(m)
		m.position = Vector3(-0.5, 0.0, 0.0)
	else:
		var conc := Props.mat(Color(0.55, 0.54, 0.5), 0.95)
		var mosaic := Props.mat(Color(0.25, 0.45, 0.58), 0.6)
		var red := Props.mat(Color(0.6, 0.18, 0.14), 0.7)
		Props.box(root, Vector3(0, 0.05, 0), Vector3(2.6, 0.18, 6.0), conc)
		Props.box(root, Vector3(1.05, 1.35, 0), Vector3(0.18, 2.6, 5.2), conc)
		Props.box(root, Vector3(0.95, 1.6, 0), Vector3(0.02, 1.4, 4.4), mosaic)
		for i in 6:
			Props.box(root, Vector3(0.93, 1.1 + 0.18 * (i % 3), -1.8 + i * 0.72), Vector3(0.02, 0.12, 0.5), red if i % 2 == 0 else conc)
		Props.box(root, Vector3(0.3, 2.72, 0), Vector3(1.9, 0.14, 5.6), conc)
		Props.box(root, Vector3(0.55, 0.45, 0), Vector3(0.4, 0.08, 3.6), Props.mat(Color(0.32, 0.22, 0.14), 0.8))
	# столб с табличкой «А»: своя модель story/models/bus_stop_sign.glb (высота 2,5 м, табличка пустая — надпись
	# на трёх языках пишет игра; лицом к виду «Спереди»), иначе — труба и белая пластина
	var own_sign: Node3D = Props.own("bus_stop_sign", 2.5)
	if own_sign:
		root.add_child(own_sign)
		own_sign.position = Vector3(-1.0, 0.0, 3.2)
		own_sign.rotation.y = -PI * 0.5                   # лицо модели (+Z) — к дороге (−X)
	else:
		var pole := Props.cyl(root, Vector3(-1.0, 1.25, 3.2), 0.04, 2.5, Props.mat(Color(0.5, 0.5, 0.5), 0.5, 0.6))
		pole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		Props.box(root, Vector3(-1.055, 2.3, 3.2), Vector3(0.02, 0.5, 0.42), Props.mat(Color(0.92, 0.9, 0.8), 0.6))   # перед столбом
	var sign := Label3D.new()
	sign.text = "А\nСанаторий\n«Оромгох»"
	sign.font_size = 42
	sign.pixel_size = 0.004
	sign.modulate = Color(0.1, 0.1, 0.1)
	sign.outline_size = 0
	sign.position = Vector3(-1.07, 2.3, 3.2)            # перед пластиной (её лицо — на x = −1,065), не за ней
	# надпись целиком на табличке 0,42 × 0,5 м на любом языке: самая длинная строка — не шире 0,36 м
	var sf: Font = sign.font if sign.font else ThemeDB.fallback_font
	var sw := 1.0
	for line in tr(sign.text).split("\n"):
		sw = maxf(sw, sf.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, sign.font_size).x)
	sign.pixel_size = minf(0.004, 0.36 / sw)
	sign.rotation.y = -PI * 0.5
	root.add_child(sign)
	# табличка у начала тропинки
	var p0: Vector3 = path[min(3, path.size() - 1)]
	var arrow := Label3D.new()
	arrow.text = "Санаторий «Оромгох» →\n120 м"
	arrow.font_size = 40
	arrow.pixel_size = 0.004
	arrow.modulate = Color(0.95, 0.93, 0.85)
	arrow.outline_size = 6
	arrow.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	add_child(arrow)
	arrow.global_position = p0 + Vector3(1.4, 1.5, 0)
	if site.has("house") and ResourceLoader.exists(HOUSE_PATH):
		_build_house()
	else:
		_build_kiosk(root.global_position)


## Дом с аптекой через дорогу от остановки (модель автора игры). Ночью в аптеке горит свет (лампы — по
## точкам из модели: шар над входом, шесть плафонов в торговом зале, подсобка и склад), входная дверь
## открывается, когда к ней подъезжаешь; провизор — за прилавком.
const HOUSE_PATH := "res://props/pharmacy_house.glb"
const HOUSE_LIGHTS := [  # локально (как в модели): позиция, цвет, сила, радиус
	[Vector3(-6.35, 2.62, 0.27), Color(1.0, 0.75, 0.45), 1.6, 6.0],
	[Vector3(-12.6, 3.16, -2.0), Color(1.0, 0.95, 0.88), 1.1, 5.5], [Vector3(-12.6, 3.16, -5.0), Color(1.0, 0.95, 0.88), 1.1, 5.5],
	[Vector3(-9.3, 3.16, -2.0), Color(1.0, 0.95, 0.88), 1.1, 5.5], [Vector3(-9.3, 3.16, -5.0), Color(1.0, 0.95, 0.88), 1.1, 5.5],
	[Vector3(-6.0, 3.16, -2.0), Color(1.0, 0.95, 0.88), 1.1, 5.5], [Vector3(-6.0, 3.16, -5.0), Color(1.0, 0.95, 0.88), 1.1, 5.5],
	[Vector3(-10.2, 3.16, -9.1), Color(1.0, 0.95, 0.88), 0.7, 4.5], [Vector3(-13.05, 3.16, -9.1), Color(1.0, 0.95, 0.88), 0.7, 4.5],
]


func _build_house() -> void:
	var hd: Dictionary = site["house"]
	house = (load(HOUSE_PATH) as PackedScene).instantiate() as Node3D
	add_child(house)
	house.global_transform = Transform3D(Basis(Vector3.UP, float(hd["yaw"])),
		Vector3(float(hd["origin"][0]), float(hd["origin"][1]), float(hd["origin"][2])))
	for l in HOUSE_LIGHTS:
		var o := OmniLight3D.new()
		o.light_color = l[1]
		o.light_energy = float(l[2])
		o.omni_range = float(l[3])
		o.omni_attenuation = 1.4
		o.shadow_enabled = false
		o.distance_fade_enabled = true
		o.distance_fade_begin = 70.0
		o.distance_fade_length = 20.0
		house.add_child(o)
		o.position = l[0]
	var aps: Array = house.find_children("*", "AnimationPlayer", true, false)
	if aps.size() > 0:
		_house_anim = aps[0]
	var counter: Array = hd["route"][0]
	kiosk_point = Vector3(float(counter[0]), float(counter[1]) + 1.0, float(counter[2]))
	# провизор сидит за прилавком на высоком табурете лицом к окошку: своя модель story_pharmacist.glb (со скелетом —
	# сидит, дышит, смотрит на покупателя), иначе — пожилая женщина в платке, сидящая, из пассажиров автобуса
	var ph_path := "res://sanatorium/models/story_pharmacist.glb"
	var seat_local := Vector3(-5.85, 0.1, -4.95)
	if ResourceLoader.exists(ph_path):
		pharmacist = Actor.new()
		pharmacist.name = "Провизор"
		add_child(pharmacist)                             # не в дом: поворот актёра — в мировых координатах
		pharmacist.setup(ph_path)
		pharmacist.global_position = house.to_global(seat_local)
		pharmacist.face(house.to_global(seat_local + Vector3(0, 0, 1)), true)
		pharmacist.set_sit(true, 0.77)                    # табурет высокий: прилавок ~1,1 м
		var b: Basis = pharmacist.global_transform.basis
		var knee: Vector3 = pharmacist.global_position + b * Vector3(0, 0.87, -0.4)
		pharmacist.set_hands(knee + b * Vector3(0.11, 0, 0), knee + b * Vector3(-0.11, 0, 0), 0.8)
		pharmacist.play("idle_loop", 0.0)
		return
	ph_path = "res://intro/assets/models/people/grandma_scarf.glb"
	if ResourceLoader.exists(ph_path):
		var ph: Node3D = (load(ph_path) as PackedScene).instantiate()
		house.add_child(ph)
		var bb := AABB()
		var first := true
		for m in ph.find_children("*", "MeshInstance3D", true, false):
			var b: AABB = (m as MeshInstance3D).transform * (m as MeshInstance3D).get_aabb()
			bb = b if first else bb.merge(b)
			first = false
		ph.position = Vector3(-5.85, 0.1 + 0.32 - bb.position.y, -4.95)   # на высоком табурете: прилавок ~1,1 м
		ph.rotation.y = PI                                # лицом к окошку (модель смотрит в −Z)


## Дверь аптеки открывается, когда коляска подъезжает (анимация из модели) — провизор впускает.
func _update_house_door() -> void:
	if _house_anim == null or _house_door_open or not pharmacy:
		return
	var hd: Array = site["house"]["route"][3]
	var dp := Vector3(float(hd[0]), float(hd[1]), float(hd[2]))
	if hero.global_position.distance_to(dp) < 4.5:
		_house_door_open = true
		if _house_anim.has_animation("Pharmacy_EntranceDoor_Open"):
			_house_anim.play("Pharmacy_EntranceDoor_Open")
		audio.play_sfx("click", 0.3)


## Аптечный киоск у начала тропинки, витриной к тропинке, на той стороне, что дальше от остановки
## (своя модель story_kiosk.glb — если есть, иначе собранный из коробок). Горит окошко — видно из леса.
func _build_kiosk(stop_pos: Vector3) -> void:
	var a: Vector3 = path[0]
	var d0: Vector3 = (path[mini(4, path.size() - 1)] - a)
	d0.y = 0.0
	d0 = d0.normalized()
	var right := Vector3(-d0.z, 0.0, d0.x)
	if (a + right * 3.0).distance_to(stop_pos) < (a - right * 3.0).distance_to(stop_pos):
		right = -right
	var c: Vector3 = a + right * 2.9 + d0 * 0.6
	c.y = terrain.height_at(c.x, c.z)
	var kiosk_path := "res://sanatorium/models/story_kiosk.glb"
	var k: Node3D = Props.glb(kiosk_path, 1.0) if ResourceLoader.exists(kiosk_path) else Props.kiosk()
	add_child(k)
	k.global_position = c
	var face: Vector3 = -right                     # витрина — к тропинке
	k.rotation.y = atan2(face.x, face.z)
	kiosk_point = c + face * 1.0 + Vector3(0, 1.0, 0)
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.85, 0.6)
	lamp.light_energy = 2.2
	lamp.omni_range = 7.0
	lamp.shadow_enabled = true
	add_child(lamp)
	lamp.global_position = c + face * 1.4 + Vector3(0, 2.3, 0)


func _build_building() -> void:
	var res: Resource = load("res://sanatorium/assets/sanatorium.glb")
	if not (res is PackedScene):
		return
	building = (res as PackedScene).instantiate() as Node3D
	add_child(building)
	var b: Dictionary = site["building"]
	building.global_position = Vector3(float(b["origin"][0]), float(b["origin"][1]), float(b["origin"][2]))
	building.rotation.y = float(b["yaw"])
	var interior: Node = building.find_child("Interior", true, false)
	if interior:
		# внутри — отдельная сцена; здесь только тамбур и вестибюль за входной дверью (в них заезжаем)
		for room_name in KEEP_ROOMS:
			var room: Node = interior.find_child(room_name, true, false)
			if room:
				room.reparent(building, true)
		interior.queue_free()
	# те же новые текстуры, что в здании (тамбур и вестибюль видны через входную дверь)
	var Game: Script = load("res://sanatorium/scripts/game.gd")
	Game.fix_coplanar(building)                      # крыша и торцы кроватей без мерцания
	Game.swap_models(building)                       # свои 3D-модели мебели (вестибюль виден через дверь)
	var Decor: Script = load("res://sanatorium/scripts/decor.gd")
	Decor.apply(building, Callable(Game, "model_type"), Callable(Game, "has_model"))   # свои картины и таблички
	for mi in building.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (mi as MeshInstance3D).mesh
		if mesh == null:
			continue
		for si in mesh.get_surface_count():
			var m: Material = mesh.surface_get_material(si)
			if m is BaseMaterial3D and Game.TEX_SET.has(m.resource_name):
				Game.retexture(m, Game.TEX_SET[m.resource_name])
			elif m is BaseMaterial3D and m.resource_name == "M_Atlas_Furniture":
				Game.retexture_atlas(m)
	var broken: Node = building.find_child("Fix_0029", true, false)      # этот плафон в здании перегорел
	if broken:
		broken.queue_free()
	var wall: Node = building.find_child("Lobby_CurtainWall_Doors", true, false)
	if wall is MeshInstance3D:
		entrance = EntranceDoor.new()
		add_child(entrance)
		if not entrance.build(wall):
			entrance = null
	door_open = entrance == null
	var lamp_col: Color = Color(1.0, 0.83, 0.62).lerp(Color(1.0, 0.85, 0.6), 0.18)
	for lp in VEST_LAMPS:
		var ol := OmniLight3D.new()
		ol.light_color = lamp_col
		ol.light_energy = 70.0 / 44.0 * 0.5
		ol.omni_range = 6.0
		ol.omni_attenuation = 1.0
		ol.light_specular = 0.35
		ol.light_volumetric_fog_energy = 0.5
		building.add_child(ol)
		ol.position = lp
	# внутри воздух без уличной дымки (как в автобусе)
	var clear := FogVolume.new()
	clear.size = Vector3(8.2, 3.4, 13.4)
	clear.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
	var fm := FogMaterial.new()
	fm.density = -1.0
	clear.material = fm
	building.add_child(clear)
	clear.position = Vector3(31.6, 2.75, 6.3)
	# внутри свой рассеянный свет (не небо): тускло-тёплый, как в здании
	var probe := ReflectionProbe.new()
	probe.size = Vector3(8.0, 3.2, 14.0)
	probe.interior = true
	probe.box_projection = true
	probe.ambient_mode = ReflectionProbe.AMBIENT_COLOR
	probe.ambient_color = Color(0.5, 0.47, 0.42)
	probe.ambient_color_energy = 0.25
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	building.add_child(probe)
	probe.position = Vector3(31.6, 2.7, 6.0)
	# окна снаружи — старое мутное стекло: внутри пусто (интерьер — отдельная сцена), и сквозь чистое стекло
	# видно «пустое здание». Тамбур и вестибюль за входной дверью остаются видны (Lobby_CurtainWall_Doors).
	var frosted := StandardMaterial3D.new()
	frosted.albedo_color = Color(0.16, 0.18, 0.18)
	frosted.roughness = 0.32
	frosted.metallic_specular = 0.7
	frosted.cull_mode = BaseMaterial3D.CULL_DISABLED
	for gname in ["EntranceBlock_Window_Glass", "MainWing_Window_Glass"]:
		var g: Node = building.find_child(gname, true, false)
		if g is MeshInstance3D:
			(g as MeshInstance3D).material_override = frosted
	# палата деда (2-й этаж): в окне за мутным стеклом тёплый свет
	var glow := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(1.96, 1.95)
	glow.mesh = qm
	var gmat := StandardMaterial3D.new()
	gmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gmat.albedo_color = Color(0.95, 0.68, 0.38)
	glow.material_override = gmat
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	building.add_child(glow)
	glow.position = Vector3(10.5, 6.425, -0.125)        # поверх стекла окна x 9,5–11,5, y 5,43–7,42 (z = −0,14)
	# одно горящее окно на 2-м этаже (палата деда)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.78, 0.45)
	l.light_energy = 2.5
	l.omni_range = 5.0
	building.add_child(l)
	l.position = Vector3(9.0, 6.0, -1.6)


## Звуки коляски — как в здании (sanatorium/scripts/wheelchair.gd): мотор тянет громче на разгоне и повороте,
## колёса шуршат по скорости.
func _chair_loop(sound: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	var st: AudioStreamWAV = (load("res://sanatorium/assets/sfx/%s.wav" % sound) as AudioStreamWAV).duplicate()
	st.loop_mode = AudioStreamWAV.LOOP_FORWARD
	st.loop_begin = 0
	st.loop_end = int(st.get_length() * st.mix_rate)
	p.stream = st
	p.volume_db = -80.0
	add_child(p)
	p.play()
	return p


func _chair_sound(v: float, w: float) -> void:
	var vmax: float = ChairDrive.SPEEDS[-1]
	var load_f: float = clampf(absf(v) / vmax + absf(w) * 0.25, 0.0, 1.2)
	_chair_motor.volume_db = lerpf(_chair_motor.volume_db, -60.0 if load_f < 0.02 else linear_to_db(0.16 + 0.5 * load_f) - 6.0, 0.2)
	_chair_motor.pitch_scale = 0.75 + 0.55 * clampf(absf(v) / vmax, 0.0, 1.0) + 0.15 * absf(w)
	var roll: float = clampf(absf(v) / vmax, 0.0, 1.0)
	_chair_wheels.volume_db = lerpf(_chair_wheels.volume_db, -60.0 if roll < 0.02 else linear_to_db(0.1 + 0.6 * roll) - 4.0, 0.2)
	_chair_wheels.pitch_scale = 0.8 + 0.4 * roll


# ================================================================================ сюжет поездки
## С кем говорит Азиз: на его реплики и реплики собеседника камера плавно поворачивается к лицу собеседника.
var face_target: Node3D = null


func say(who: String, text: String, sec := 0.0) -> void:
	_skip = false
	if who in ["hero", "mom", "pharmacist"]:
		var partner: Node3D = pharmacist if (who == "pharmacist" or (who == "hero" and pharmacist != null and phase == "walk" and pharmacy and hero.global_position.distance_to(pharmacist.global_position) < 4.0)) else mom
		if partner != null and partner.visible and partner.global_position.distance_to(hero.global_position) < 6.0:
			face_target = partner
	talking = who == "mom" or who == "hero"
	mom_speaking = who == "mom"
	if mom_speaking and (phase == "ride" or phase == "arrive"):
		mom.play("talk_loop", 0.35)
	await ui.line(who, text, sec)
	_skip = false
	face_target = null
	talking = false
	if mom_speaking and (phase == "ride" or phase == "arrive"):
		mom.play("idle_loop", 0.45)
	mom_speaking = false


func wait(sec: float) -> void:
	await get_tree().create_timer(sec, false).timeout


func _ride_story() -> void:
	await GameState.fade_to(0.0, 2.5)
	await ui.title("THE LAST SHAKE", "Последний Скачок · Soʻnggi Silkiniş", 2.5, 72)
	ui.set_objective("Поговори с мамой — наведи на неё взгляд и нажми E")
	ui.hint("Мышь — осмотреться   ·   E — поговорить (посмотри на маму)   ·   Tab — ускорить поездку   ·   Esc — меню", 9.0)
	await wait(1.5)
	await say("thought", "Опять этот туман. Даже дороги не видно.")


func _talk() -> void:
	if talked or talking:
		return
	talked = true
	ui.set_objective("")
	ui.set_prompt("")
	await say("hero", "Мам… А дедушка вообще знает, что мы едем?")
	await say("mom", "Знает.")
	await say("hero", "Ты ему звонила? Он же не любит, когда без предупреждения.")
	await wait(1.2)
	await say("mom", "Он нас ждёт, Азиз.")
	await say("hero", "Почему его увезли так далеко? Тут же на сто километров никого.")
	await say("mom", "Врачи так решили. Там тихо.")
	await wait(1.5)
	await say("hero", "Ты с утра на меня даже не смотришь. Что-то случилось?")
	await say("mom", "Хватит. Смотри в окно. Скоро выходим.")
	ui.set_objective("Едем к деду в санаторий «Оромгох»")


func _arrival() -> void:
	phase = "arrive"
	ui.set_prompt("")
	await say("driver", "«Оромгох»… Вам точно сюда? Там же давно никого нет.")
	await say("mom", "Нам сюда.")
	if not talked:
		await say("mom", "Азиз, выходим.")
	bus.door_open["middle"] = 0.0
	audio.play_sfx("hiss", 0.8)
	var tw := create_tween()
	tw.tween_method(_set_door, 0.0, 1.0, 1.6)
	await tw.finished
	await GameState.fade_to(1.0, 1.2)
	audio.play_sfx("ramp", 0.6)
	await wait(1.5)
	audio.set_motor(0.6)
	await wait(1.4)
	audio.set_motor(0.0)
	_go_outside()


func _set_door(f: float) -> void:
	bus.door_open["middle"] = f
	bus.door_open["front"] = f


func _go_outside() -> void:
	phase = "walk"
	ui.hide_line()
	# герой и мама — на остановке, у начала тропинки
	hero.reparent(self, false)
	hero.global_position = path[0]
	var d0: Vector3 = (path[4] - path[0]).normalized()
	hero.rotation = Vector3(0.0, atan2(-d0.x, -d0.z), 0.0)
	look_yaw = 0.0
	look_pitch = -0.05
	mom.reparent(self, false)
	mom_s = 3.0
	mom.global_position = _path_at(mom_s)
	mom.set_arm(null)
	mom.set_look(null)
	walk_s = 0.0
	drive_model.stop()
	set_day(0.45)
	audio.set_forest(0.0, 0.2)
	await wait(0.6)
	await GameState.fade_to(0.0, 1.5)
	_depart_bus()
	await say("mom", "Тут недалеко. Не отставай.")
	ui.set_objective("Езжай за мамой по тропинке к санаторию")
	ui.hint("W / S — ехать   ·   A / D — поворот   ·   Q / R — скорость   ·   F — фонарик", 7.0)


func _depart_bus() -> void:
	audio.play_sfx("hiss", 0.6)
	var tw := create_tween()
	tw.tween_method(_set_door, 1.0, 0.0, 1.4)
	await tw.finished
	await wait(0.8)
	_bus_away = true
	_bus_v = 0.0


# ================================================================================ тропинка
func _path_at(dist: float) -> Vector3:
	dist = clampf(dist, 0.0, path_cum[-1])
	var i: int = path_cum.bsearch(dist)
	i = clampi(i, 1, path.size() - 1)
	var a: float = path_cum[i - 1]
	var b: float = path_cum[i]
	var f: float = (dist - a) / maxf(b - a, 0.0001)
	return (path[i - 1] as Vector3).lerp(path[i], f)


## Ближайшая точка тропинки: [расстояние от начала, точка].
func _path_nearest(p: Vector3) -> Array:
	var best := INF
	var bs := 0.0
	var bp: Vector3 = path[0]
	var lo: int = maxi(1, path_cum.bsearch(walk_s) - 12)
	var hi: int = mini(path.size(), lo + 30)
	var bi: int = lo
	for i in range(lo, hi):
		var a: Vector3 = path[i - 1]
		var b: Vector3 = path[i]
		var ab := Vector3(b.x - a.x, 0, b.z - a.z)
		var t: float = clampf(Vector3(p.x - a.x, 0, p.z - a.z).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
		var q: Vector3 = a.lerp(b, t)
		var dd: float = Vector2(p.x - q.x, p.z - q.z).length_squared()
		if dd < best:
			best = dd
			bs = path_cum[i - 1] + (path_cum[i] - path_cum[i - 1]) * t
			bp = q
			bi = i
	return [bs, bp, bi]


func _walk_events() -> void:
	_event_busy = true
	await _walk_event()
	_event_busy = false


func _walk_event() -> void:
	if pharmacy:
		await _pharmacy_event()
		return
	if walk_s > 25.0 and not _events.has("crow"):
		_events["crow"] = true
		audio.play_sfx("crow", 0.7)
		await say("hero", "Как тихо… Даже птиц не слышно.")
		await say("mom", "Не останавливайся.")
	elif walk_s > 55.0 and not _events.has("snap"):
		_events["snap"] = true
		audio.play_sfx("snap", 0.9)
		_mom_hold = true
		mom.face(path[0])
		mom.set_look(path[0] + Vector3(0, 1.5, 0))
		await say("mom", "Тихо.")
		await wait(1.4)
		await say("hero", "Что? Там кто-то есть?")
		await wait(0.8)
		mom.set_look(null)
		await say("mom", "Зверь, наверное. Пошли.")
		_mom_hold = false
	elif walk_s > 70.0 and not _events.has("dark"):
		_events["dark"] = true
		if not torch.visible:
			await say("mom", "Темнеет. Включи фонарь, он у тебя на коляске.")
			ui.hint("F — фонарик", 5.0)
	elif walk_s > 92.0 and not _events.has("building"):
		_events["building"] = true
		await say("mom", "Вот он.")
		await say("hero", "Мам… Тут окна выбиты. Здесь вообще кто-нибудь лечится?")
		await say("mom", "Поднимайся по пандусу. Дедушка ждёт.")
	elif guided and _mom_aside and walk_s > door_stop_s - 3.5 and not _events.has("door"):
		_events["door"] = true
		mom.set_look(head.global_position)
		await say("mom", "Открывай. Я за тобой.")
		mom.set_look(null)


# ================================================================================ кадр
func _process(dt: float) -> void:
	if phase == "load" or get_tree().paused:
		return
	time += dt
	if phase == "ride" or phase == "arrive":
		_update_ride(dt)
	elif phase == "walk" or phase == "end":
		_update_walk(dt)
	if _bus_away:
		_bus_v = minf(_bus_v + 0.9 * dt, 11.0)
		s += _bus_v * dt
		_place_bus(dt)
		audio.engine_gain = clampf(1.0 - bus.global_position.distance_to(hero.global_position) / 120.0, 0.0, 1.0) * 0.8
		audio.update(_bus_v, 0.9, true)
		if bus.global_position.distance_to(hero.global_position) > 260.0:
			_bus_away = false
			bus.visible = false
			audio.fade_engine_out()
	if face_target != null and is_instance_valid(face_target) and face_target.has_method("head_pos"):
		var lp: Vector3 = head.get_parent().to_local(face_target.head_pos()) - head.position
		var want_yaw: float = clampf(atan2(-lp.x, -lp.z), -2.2, 2.2)
		var want_pitch: float = clampf(atan2(lp.y, Vector2(lp.x, lp.z).length()), -1.2, 1.0)
		var k: float = 1.0 - exp(-5.0 * dt)
		look_yaw = lerp_angle(look_yaw, want_yaw, k)
		look_pitch = lerpf(look_pitch, want_pitch, k)
	head.rotation = Vector3(look_pitch, look_yaw, 0.0)
	_update_globals()
	terrain.update_lods(cam.global_position)
	forest.lod_manager.update(cam)


func _update_ride(dt: float) -> void:
	var k: float = FAST if Input.is_action_pressed("fast_forward") and phase == "ride" else 1.0
	var sdt: float = dt * k
	var left: float = fposmod(s_stop - s, road.length)
	if left > road.length - 50.0:
		left = 0.0
	var vmax: float = minf(CRUISE, sqrt(LAT_ACC / maxf(_curvature(s + v * 2.5), 0.0001)))
	vmax = minf(vmax, sqrt(2.0 * DECEL * maxf(left - 0.5, 0.0)))
	var acc: float = ACCEL if v < vmax else -DECEL * 1.3
	v = clampf(v + acc * sdt, 0.0, maxf(vmax, 0.0))
	s += v * sdt
	_place_bus(dt)
	audio.update(v, acc, true)
	audio.set_forest(1.0, 0.0)
	set_day(lerpf(0.0, 0.38, 1.0 - left / RIDE_DISTANCE))
	if phase == "ride" and left < 0.6 and v < 0.05:
		v = 0.0
		_arrival()
	# коляска стоит на месте (на тормозе) — в автобусе не ездим, только смотрим
	chair_model.set_input(0.0, 0.0, dt)
	# мама стоит рядом: смотрит в окно — а в разговоре на сына
	if talking:
		mom.set_look(head.global_position)
	else:
		var base: Vector3 = mom.position
		var drift := Vector3(sin(time * 0.13) * 0.6, sin(time * 0.21) * 0.25, cos(time * 0.17) * 0.8)
		mom.set_look(bus.body.to_global(base + Vector3(-3.8, 1.4, -0.4) + drift))
	# навести взгляд на маму → E
	var to: Vector3 = mom.head_pos() - cam.global_position
	var aimed: bool = to.length() < 2.8 and (-cam.global_transform.basis.z).dot(to.normalized()) > 0.96
	ui.set_prompt("[E] Поговорить с мамой" if aimed and not talked and not talking and phase == "ride" else "")
	if aimed and Input.is_action_just_pressed("interact") and phase == "ride":
		_talk()


func _update_walk(dt: float) -> void:
	if phase == "end":
		return
	_drive(dt)
	# темнеет по мере продвижения по лесу (и просто со временем)
	set_day(maxf(day, lerpf(0.45, 1.0, minf(walk_s / maxf(forest_end_s, 1.0), 1.0))))
	set_day(day + dt * 0.0006)
	if pharmacy and has_pills:
		# назад от аптеки — светает: по пройденному пути (к двери — солнце над лесом) и понемногу со временем
		if _dawn_from < 0.0:
			_dawn_from = walk_s
		# светает плавно весь путь назад: синий час, восход ещё в лесу, к дверям здания — «золотой час»
		var along: float = clampf((walk_s - _dawn_from) / maxf((door_stop_s - _dawn_from) * 0.92, 10.0), 0.0, 1.0)
		set_dawn(maxf(dawn + dt / 240.0, along))
		audio.set_forest(0.0, 1.0 - dawn, smoothstep(0.25, 0.8, dawn))
	else:
		audio.set_forest(0.0, day)
	_drone.volume_db = lerpf(-40.0, -15.0, smoothstep(0.45, 0.9, day))
	_update_mom_walk(dt)
	_update_house_door()
	var at_kiosk: bool = pharmacy and not has_pills and Vector2(hero.global_position.x - kiosk_point.x,
		hero.global_position.z - kiosk_point.z).length() < (1.3 if house else 2.6)
	if at_kiosk:
		ui.set_prompt("[E] Купить цитрамон")
		if Input.is_action_just_pressed("interact"):
			_buy_pills()
	elif guided and not door_open and not _door_busy and _mom_aside and walk_s > door_stop_s - 0.6 and (not pharmacy or has_pills):
		ui.set_prompt("[E] Открыть дверь")
		if Input.is_action_just_pressed("interact"):
			_open_entrance()
	elif not _door_busy:
		ui.set_prompt("")
	if guided and door_open and walk_s >= path_cum[-1] - 0.15:
		if pharmacy:
			_enter_real_hospital()
		else:
			_enter_building()
		return
	if not talking and not _event_busy:
		_walk_events()


## Езда как в здании (story/chair_drive.gd): W/S, A/D, Q/R — скорость. Не дальше коридора от середины
## маршрута (тропинка — 1,6 м, марши пандуса — 0,3 м), у края коляска упирается. На пандусе — по высоте
## пандуса и с наклоном. Маму впереди не обогнать; закрытую дверь не проехать.
func _drive(dt: float) -> void:
	if drive_model.handle_speed_keys():
		ui.hint(GameState.t("Скорость %d из 5") % (drive_model.speed_level + 1), 1.5)
		chair_model.set_speed(drive_model.speed_level)
	var j: Vector2 = drive_model.joystick()
	hero.rotation.y += drive_model.step(j, dt)
	var fwd: Vector3 = -hero.global_transform.basis.z
	fwd = Vector3(fwd.x, 0.0, fwd.z).normalized()
	var want: Vector3 = hero.global_position + fwd * drive_model.v * dt
	var near: Array = _path_nearest(want)
	var s_new: float = float(near[0])
	var q: Vector3 = near[1]
	var i: int = int(near[2])
	var half: float = minf(float(path_half[i - 1]), float(path_half[i]))
	var off := Vector3(want.x - q.x, 0.0, want.z - q.z)
	var hit := false
	if off.length() > half:
		off = off.normalized() * half
		hit = true
	# дальше нельзя: мама впереди (пока идёт с нами), закрытая дверь, конец маршрута
	var limit: float = path_cum[-1]
	if not _mom_aside:
		limit = minf(limit, mom_s - 1.1)
	if not door_open:
		limit = minf(limit, door_stop_s)
	if s_new > limit:
		s_new = maxf(limit, 0.0)
		q = _path_at(s_new)
		hit = true
	walk_s = s_new
	var p := Vector3(q.x + off.x, 0.0, q.z + off.z)
	if i < forest_count:
		p.y = lerpf(q.y, terrain.height_at(p.x, p.z), clampf(off.length() / PATH_HALF, 0.0, 1.0))
	else:
		p.y = q.y
	if hit and absf(drive_model.v) > 0.3:
		drive_model.blocked(0.35)
	hero.global_position = p
	guided = walk_s > forest_end_s - 0.3
	# уклон: нос вверх, если едешь вверх по пандусу
	var up: Vector3 = _path_at(walk_s + 0.5) - _path_at(walk_s - 0.5)
	var flat := Vector2(up.x, up.z)
	var slope := 0.0
	if guided and flat.length() > 0.05:
		slope = atan2(up.y, flat.length()) * Vector2(fwd.x, fwd.z).dot(flat.normalized())
	hero.rotation.x = lerpf(hero.rotation.x, slope, 1.0 - exp(-6.0 * dt))
	chair_model.set_input(j.x, j.y, dt)
	_chair_sound(drive_model.v, drive_model.w)
	# конец тропинки: дальше — пандус
	if guided and not _events.has("ramp"):
		_events["ramp"] = true
		ui.set_objective("Поднимись по пандусу ко входу")
		ui.hint("Пандус узкий: веди коляску ровно, на средней площадке — разворот", 6.0)
		if not _preload:
			_preload = true
			ResourceLoader.load_threaded_request(GameState.SANATORIUM)     # здание грузится заранее


## Мама идёт на ~3 м впереди и ждёт, если отстал; наверху пандуса отходит к двери и ждёт там.
func _update_mom_walk(_dt: float) -> void:
	var want: float = minf(walk_s + 3.2, mom_stop_s)
	if _mom_hold:
		if not mom.is_moving():
			mom.play("talk_loop" if mom_speaking else "idle_loop", 0.4)
		return
	if mom_s >= mom_stop_s - 0.35 and not _mom_aside:          # дошла до площадки у двери
		_mom_aside = true
		_mom_hold = true
		_mom_to_door()
		return
	# плавно: скорость растёт и падает постепенно, идёт/стоит — с запасом (без дёрганья туда-сюда),
	# к сыну поворачивается, только когда постоит
	var dt: float = get_process_delta_time()
	var gap: float = want - mom_s
	var target_v: float = clampf(gap * 0.9, 0.0, 1.25) if gap > 0.15 else 0.0
	_mom_v = move_toward(_mom_v, target_v, 1.6 * dt)
	mom_s = minf(mom_s + _mom_v * dt, want)
	if _mom_v > 0.02:
		mom.global_position = _path_at(mom_s)
		mom.face(_path_at(mom_s + 1.5))
	if _mom_v > 0.25:
		_mom_still = 0.0
		mom.play("walk_loop", 0.35, clampf(_mom_v / 1.24, 0.55, 1.1))
	elif _mom_v < 0.08:
		_mom_still += dt
		mom.play("talk_loop" if mom_speaking else "idle_loop", 0.45)
		if _mom_still > 1.2:
			mom.face(hero.global_position)


func _mom_to_door() -> void:
	await mom.go_and_wait([site_xf * MOM_DOOR], 1.1)
	mom.face(hero.global_position)
	ui.set_objective("Открой дверь (E)")


func _open_entrance() -> void:
	if door_open or _door_busy or entrance == null:
		return
	_door_busy = true
	ui.set_prompt("")
	audio.play_sfx("click", 0.4)
	await entrance.open(1.7)
	door_open = true
	_door_busy = false
	ui.set_objective("Заезжай внутрь")


## В тамбуре: мама заходит следом, Азиз оглядывается — дверь закрывается — дальше санаторий с этого места.
func _enter_building() -> void:
	phase = "end"
	drive_model.stop()
	ui.set_objective("")
	ui.set_prompt("")
	chair_model.set_input(0.0, 0.0, 0.05)
	audio.set_motor(0.0)
	_mom_hold = true
	mom.set_look(null)
	var pts := []
	for q in MOM_INSIDE:
		pts.append(site_xf * (q as Vector3))
	mom.go(pts, 1.1)
	await wait(0.5)
	var tw := create_tween()
	tw.tween_property(self, "look_yaw", 2.45, 1.8).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.parallel().tween_property(self, "look_pitch", -0.1, 1.8)
	while mom.is_moving():
		await get_tree().process_frame
	mom.face(hero.global_position)
	if entrance:
		await entrance.close(1.0)
	audio.set_forest(0.0, 0.0)
	await wait(0.5)
	var inv: Transform3D = site_xf.affine_inverse()
	GameState.entry = {"pos": inv * hero.global_position, "yaw": wrapf(hero.rotation.y - float(site["building"]["yaw"]), -PI, PI),
		"mom": inv * mom.global_position}
	GameState.go(GameState.SANATORIUM, "start", _preload)


# ================================================================================ глава 5: аптека
## Ночь. Азиз выехал из санатория: вниз по пандусу и по тропинке к остановке, у остановки — аптечный киоск.
## По дороге раз-два странный звук, но никто не нападает. С цитрамоном — назад, в дверь: внутри уже другое.
func _start_pharmacy() -> void:
	phase = "walk"
	bus.visible = false
	hero.reparent(self, false)
	mom.visible = false
	_mom_aside = true
	_mom_hold = true
	for k in ["crow", "snap", "dark", "building", "door", "ramp"]:
		_events[k] = true
	var s0: float = door_stop_s - 0.4
	walk_s = s0
	var a: Vector3 = _path_at(s0)
	var b: Vector3 = _path_at(s0 - 1.0)
	hero.global_position = a
	hero.rotation = Vector3(0.0, atan2(-(b.x - a.x), -(b.z - a.z)), 0.0)
	look_yaw = 0.0
	look_pitch = -0.08
	drive_model.stop()
	guided = true
	set_day(1.0)
	torch.visible = true
	audio.set_forest(0.0, 1.0)
	_update_globals()
	await GameState.fade_to(0.0, 1.5)
	ui.set_objective("Сходи в аптеку — через дорогу от остановки")
	ui.hint("W / S — ехать   ·   A / D — поворот   ·   Q / R — скорость   ·   F — фонарик", 7.0)


func _pharmacy_event() -> void:
	if not has_pills and walk_s - pre_s < 80.0 and walk_s - pre_s > 40.0 and not _events.has("p_snap"):
		_events["p_snap"] = true
		audio.play_sfx("snap", 0.9)
		await wait(1.0)
		await say("thought", "Просто ветка… Просто ветка.")
	elif not has_pills and walk_s - pre_s < 38.0 and walk_s - pre_s > 6.0 and not _events.has("p_whisper"):
		_events["p_whisper"] = true
		var w := AudioStreamPlayer3D.new()
		w.stream = load("res://sanatorium/assets/sfx/whisper_far.wav")
		w.volume_db = 6.0
		w.unit_size = 6.0
		add_child(w)
		w.global_position = hero.global_position + Vector3(randf_range(-4.0, 4.0), 7.0, randf_range(-4.0, 4.0))
		w.finished.connect(w.queue_free)
		w.play()
		await wait(1.4)
		await say("thought", "Кто здесь?..")
	elif has_pills and walk_s - pre_s > 45.0 and not _events.has("p_crow"):
		_events["p_crow"] = true
		audio.play_sfx("crow", 0.6)


func _buy_pills() -> void:
	if has_pills:
		return
	has_pills = true
	ui.set_prompt("")
	if pharmacist:
		pharmacist.set_look(cam.global_position)
	if house:
		await say("pharmacist", "Слушаю.")
		await say("hero", "Цитрамон. Вот бумажка.")
		await say("pharmacist", "Тридцать две копейки.")
	audio.play_sfx("click", 0.6)
	await wait(0.6)
	audio.play_sfx("click", 0.4)
	ui.hint("Цитрамон — у тебя", 3.0)
	ui.set_objective("Отнеси таблетку маме — палата 204")
	if not _preload:
		_preload = true
		ResourceLoader.load_threaded_request(GameState.SANATORIUM)


## С таблеткой — в тамбур: дверь закрывается за спиной, дальше санаторий (настоящая больница) с этого места.
func _enter_real_hospital() -> void:
	phase = "end"
	drive_model.stop()
	ui.set_objective("")
	ui.set_prompt("")
	chair_model.set_input(0.0, 0.0, 0.05)
	audio.set_motor(0.0)
	if entrance:
		await entrance.close(1.0)
	audio.set_forest(0.0, 0.0)
	await wait(0.4)
	var inv: Transform3D = site_xf.affine_inverse()
	GameState.entry = {"pos": inv * hero.global_position, "yaw": wrapf(hero.rotation.y - float(site["building"]["yaw"]), -PI, PI)}
	GameState.go(GameState.SANATORIUM, "real", _preload)


func _unhandled_input(event: InputEvent) -> void:
	if get_tree().paused and not event.is_action_pressed("pause"):
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		look_yaw = clampf(look_yaw - event.relative.x * MOUSE_SENS * GameState.mouse_sens, -2.2, 2.2)
		look_pitch = clampf(look_pitch - event.relative.y * MOUSE_SENS * GameState.mouse_sens, -1.2, 1.0)
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not get_tree().paused:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event.is_action_pressed("flashlight") and phase == "walk":
		torch.visible = not torch.visible
		audio.play_sfx("click", 0.5)

