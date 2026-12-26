extends Node
## Настройки игрока, клавиши, пресеты графики, адаптивное разрешение и сохранение прогресса.

signal changed
signal quality_applied

const PATH := "user://settings.cfg"
const LANGS := ["ru", "uz", "en"]
enum Quality { LOW, MEDIUM, HIGH }

## Параметры пресетов. Всё тяжёлое в сцене читает значения отсюда.
const PRESETS := {
	Quality.LOW: {vol_fog = false, spot_shadow = 1024, moon_shadow = false, lod = 0.72, grass = 0.45, view = 62.0, scale = 0.8, min_scale = 0.55, ssao = false, glow = false, msaa = 0, extra_lights = false, aniso = 2},
	Quality.MEDIUM: {vol_fog = true, spot_shadow = 2048, moon_shadow = false, lod = 1.0, grass = 0.8, view = 80.0, scale = 0.9, min_scale = 0.6, ssao = false, glow = true, msaa = 0, extra_lights = true, aniso = 4},
	Quality.HIGH: {vol_fog = true, spot_shadow = 2048, moon_shadow = true, lod = 1.3, grass = 1.0, view = 95.0, scale = 1.0, min_scale = 0.7, ssao = true, glow = true, msaa = 0, extra_lights = true, aniso = 8},
}

var language := "ru"
var quality: int = Quality.MEDIUM
var volume := 0.9
var voice_volume := 1.0
var music_volume := 0.8
var sensitivity := 1.0
var invert_y := false
var fullscreen := true
var subtitle_scale := 1.0
var system_voice := true
var adaptive := true
var head_bob := true
var progress := 0          ## до какой сцены дошёл игрок (для «Продолжить»)
var first_run := true

var _t := 0.0
var _frames := 0
var _ceiling := 1.0
var _calm := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_register_input()
	_load()
	apply()


func p(key: String) -> Variant:
	return PRESETS[quality][key]


## Свет с рисунком пятна. В OpenGL рисунок не проецируется, и луч вышел бы сплошным и слепящим:
## там берём слабее и с мягким краем. Возвращает рабочую силу света.
func shaped(l: SpotLight3D, cookie: Texture2D, energy: float, compat_mul: float) -> float:
	if is_compat():
		energy *= compat_mul
		l.spot_angle_attenuation = 1.7
	else:
		l.light_projector = cookie
	l.light_energy = energy
	return energy


func is_compat() -> bool:
	return RenderingServer.get_current_rendering_method() == "gl_compatibility"


func _register_input() -> void:
	var map := {
		"move_forward": [KEY_W, KEY_UP], "move_back": [KEY_S, KEY_DOWN], "move_left": [KEY_A, KEY_LEFT], "move_right": [KEY_D, KEY_RIGHT],
		"run": [KEY_SHIFT], "crouch": [KEY_CTRL, KEY_C], "flashlight": [KEY_F], "interact": [KEY_E], "calm": [KEY_SPACE],
		"look_back": [KEY_Q], "skip_line": [KEY_ENTER, KEY_KP_ENTER], "pause": [KEY_ESCAPE], "blinker_left": [KEY_Z],
	}
	var pad := {
		"interact": JOY_BUTTON_X, "calm": JOY_BUTTON_A, "crouch": JOY_BUTTON_B, "flashlight": JOY_BUTTON_Y, "run": JOY_BUTTON_LEFT_STICK,
		"pause": JOY_BUTTON_START, "blinker_left": JOY_BUTTON_LEFT_SHOULDER, "look_back": JOY_BUTTON_RIGHT_SHOULDER, "skip_line": JOY_BUTTON_BACK,
	}
	var axes := {"move_left": [JOY_AXIS_LEFT_X, -1.0], "move_right": [JOY_AXIS_LEFT_X, 1.0], "move_forward": [JOY_AXIS_LEFT_Y, -1.0], "move_back": [JOY_AXIS_LEFT_Y, 1.0]}
	for a: String in map:
		if not InputMap.has_action(a):
			InputMap.add_action(a, 0.25)
		for k: int in map[a]:
			var e := InputEventKey.new()
			e.physical_keycode = k as Key
			InputMap.action_add_event(a, e)
		if pad.has(a):
			var b := InputEventJoypadButton.new()
			b.button_index = pad[a]
			b.device = -1
			InputMap.action_add_event(a, b)
		if axes.has(a):
			var m := InputEventJoypadMotion.new()
			m.axis = axes[a][0]
			m.axis_value = axes[a][1]
			m.device = -1
			InputMap.action_add_event(a, m)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	InputMap.action_add_event("interact", click)


func _load() -> void:
	var c := ConfigFile.new()
	if c.load(PATH) == OK:
		first_run = false
		for k in ["language", "quality", "volume", "voice_volume", "music_volume", "sensitivity", "invert_y", "fullscreen", "subtitle_scale", "system_voice", "adaptive", "head_bob", "progress"]:
			set(k, c.get_value("game", k, get(k)))
	else:
		var l := OS.get_locale_language()
		language = l if l in LANGS else ("ru" if l in ["be", "kk", "ky", "tg", "uk"] else "en")
		quality = _guess_quality()
	quality = clampi(quality, 0, 2)
	if language not in LANGS:
		language = "ru"


func save() -> void:
	var c := ConfigFile.new()
	for k in ["language", "quality", "volume", "voice_volume", "music_volume", "sensitivity", "invert_y", "fullscreen", "subtitle_scale", "system_voice", "adaptive", "head_bob", "progress"]:
		c.set_value("game", k, get(k))
	c.save(PATH)


## Встроенная графика или OpenGL-режим -> низкий пресет, остальные стартуют со среднего.
func _guess_quality() -> int:
	if is_compat():
		return Quality.LOW
	match RenderingServer.get_video_adapter_type():
		RenderingDevice.DEVICE_TYPE_DISCRETE_GPU:
			return Quality.MEDIUM
		_:
			return Quality.LOW


func apply() -> void:
	_bus("Master", volume)
	_bus("Voice", voice_volume)
	_bus("Music", music_volume)
	var headless := DisplayServer.get_name() == "headless"
	if not headless and not OS.get_cmdline_args().has("--windowed") and not _is_test():
		var m := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
		if DisplayServer.window_get_mode() != m:
			DisplayServer.window_set_mode(m)
	var vp := get_viewport()
	_ceiling = p("scale")
	vp.scaling_3d_scale = _ceiling
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR if is_compat() else Viewport.SCALING_3D_MODE_FSR
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED if is_compat() else Viewport.SCREEN_SPACE_AA_FXAA
	vp.msaa_3d = Viewport.MSAA_2X if is_compat() and quality > 0 else Viewport.MSAA_DISABLED
	vp.positional_shadow_atlas_size = p("spot_shadow")
	RenderingServer.directional_shadow_atlas_set_size(2048 if p("moon_shadow") else 1024, true)
	changed.emit()
	quality_applied.emit()


func _is_test() -> bool:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--auto") or a.begins_with("--shot") or a.begins_with("--test"):
			return true
	return false


func _bus(bus_name: String, v: float) -> void:
	var i := AudioServer.get_bus_index(bus_name)
	if i >= 0:
		AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v, 0.0001)))
		AudioServer.set_bus_mute(i, v < 0.005)


## Держим 60 к/с: каждые полсекунды подстраиваем внутреннее разрешение 3D в пределах пресета.
func _process(dt: float) -> void:
	if not adaptive or Engine.time_scale != 1.0 or get_tree().paused:
		return
	_t += dt
	_frames += 1
	if _t < 0.5:
		return
	var ms := _t / _frames * 1000.0
	_t = 0.0
	_frames = 0
	var vp := get_viewport()
	var s := vp.scaling_3d_scale
	if ms > 17.6 and s > p("min_scale"):
		_ceiling = maxf(p("min_scale"), s - 0.02)
		vp.scaling_3d_scale = maxf(p("min_scale"), s - (0.1 if ms > 24.0 else 0.05))
		_calm = 0.0
	elif ms < 17.0:
		_calm += 0.5
		if _calm > 6.0 and s < p("scale"):
			vp.scaling_3d_scale = minf(p("scale"), s + 0.05)
			_calm = 0.0
