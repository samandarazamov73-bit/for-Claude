extends CanvasLayer
## Счётчик кадров: F3 показывает к/с, время видеокарты и внутреннее разрешение.
## В режиме --bench копит кадры каждой сцены и печатает среднее, худший 1 % и нагрузку.

var _sm: StoryManager
var _bench := false
var _limit := 0.0
var _label := Label.new()
var _t := 0.0
var _n := 0
var _scene := 0
var _ms: PackedFloat32Array = []
var _gpu := 0.0
var _last := 0
var _slow: Array = []   ## [мс, секунда сцены] — самые долгие кадры
var _tris := 0
var _draws := 0


func _init(sm: StoryManager, bench: float) -> void:
	_sm = sm
	_bench = bench >= 0.0
	_limit = bench
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	_label.position = Vector2(16, 10)
	_label.add_theme_font_size_override("font_size", 20)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 6)
	_label.visible = false
	add_child(_label)
	if _bench:
		_measure(true)
		print("[bench] ", RenderingServer.get_video_adapter_name(), " | ", RenderingServer.get_current_rendering_driver_name(), " | ", RenderingServer.get_current_rendering_method(), " | окно ", get_window().size, " | экран ", DisplayServer.screen_get_size(), " | пресет ", Settings.quality)


func _measure(on: bool) -> void:
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), on)


func _input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and e.physical_keycode == KEY_F3:
		_label.visible = not _label.visible
		_measure(_label.visible or _bench)


func _gpu_ms() -> float:
	return RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())


func _process(dt: float) -> void:
	if _bench:
		_collect()
	if not _label.visible:
		return
	_t += dt
	_n += 1
	if _t >= 0.5:
		var px := Vector2(get_window().size) * get_viewport().scaling_3d_scale
		_label.text = "%d FPS   GPU %.1f ms   3D %d×%d" % [roundi(_n / _t), _gpu_ms(), px.x, px.y]
		_t = 0.0
		_n = 0


## Время берём по часам: dt движок обрезает на долгих кадрах.
func _collect() -> void:
	var now := Time.get_ticks_usec()
	var dt := (now - _last) / 1000000.0
	_last = now
	if _sm.index != _scene or _sm.scene == null:
		_report()
		_scene = _sm.index
	if _sm.scene == null or _sm.scene.clock < 1.0:
		return
	_ms.append(dt * 1000.0)
	if dt > 0.03:
		_slow.append([roundi(dt * 1000.0), snappedf(_sm.scene.clock, 0.1)])
	_gpu += _gpu_ms()
	_tris = maxi(_tris, int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)))
	_draws = maxi(_draws, int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)))
	if _limit > 0.0 and _sm.scene.clock > _limit:
		get_tree().quit()


func _report() -> void:
	if _ms.size() > 30:
		var sum := 0.0
		for v in _ms:
			sum += v
		var s := _ms.duplicate()
		s.sort()
		print("[bench] сцена %d: %.1f к/с, 1%% худших %.1f к/с, GPU %.2f мс, до %d тыс. треугольников, до %d вызовов, масштаб 3D %.2f" % [_scene, 1000.0 * _ms.size() / sum, 1000.0 / s[int(s.size() * 0.99)], _gpu / _ms.size(), _tris / 1000, _draws, get_viewport().scaling_3d_scale])
		_slow.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
		print("[bench] сцена %d, кадров дольше 30 мс: %d; худшие (мс, секунда): %s" % [_scene, _slow.size(), _slow.slice(0, 12)])
	_ms.clear()
	_slow.clear()
	_gpu = 0.0
	_tris = 0
	_draws = 0


func _exit_tree() -> void:
	_report()
