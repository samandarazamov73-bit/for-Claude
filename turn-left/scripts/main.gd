extends Node
## Вход в игру: меню на фоне ночного лагеря, запуск сюжета, пауза. Ключи для проверки:
##   -- --autoplay[=скорость] --scene=N --until=N     автопрохождение
##   -- --autoplay --lag=40                           бот медлит перед каждым делом: проверка напоминаний
##   -- --shots=папка                                 снимок экрана каждые 15 секунд игры
##   -- --autoplay --bench[=секунд]                   замер кадров по сценам, итог строками [bench]; с числом — только начало сцены
##   -- --scale3d=1.3                                 закрепить масштаб 3D (проверка нагрузки большого экрана)
## F3 в игре — счётчик кадров.

var sm := StoryManager.new()
var in_game := false
var _away := false   ## окно не в фокусе
var cam := Camera3D.new()
var _t := 0.0
var _shots := ""
var _shot_t := 0.0
var _shot_step := 15.0
var _total := 0.0
var _mark := 0
var _frames := 0
var _at: Array = []
var _shot_only := false
var _bench := -1.0   ## -1 нет замера, 0 до конца, иначе секунд на сцену


func _ready() -> void:
	add_child(sm)
	add_child(cam)
	cam.fov = 58.0
	Hud.menu.start_requested.connect(play)
	Hud.menu.resumed.connect(_resume)
	Hud.menu.restart_requested.connect(func() -> void:
		_resume()
		sm.restart())
	Hud.menu.menu_requested.connect(to_menu)
	sm.finished.connect(_on_finished)
	sm.scene_started.connect(func(_i: int) -> void:
		if _away and not sm.auto:
			pause())          # пока грузилось, игрок ушёл в другое окно
	var auto := false
	var speed := 1.0
	var from := 1
	var stage := 0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--autoplay"):
			auto = true
			speed = float(a.get_slice("=", 1)) if a.contains("=") else 1.0
		elif a.begins_with("--lang="):
			Settings.language = a.get_slice("=", 1)
		elif a.begins_with("--scene="):
			from = int(a.get_slice("=", 1))
		elif a.begins_with("--stage="):
			stage = int(a.get_slice("=", 1))
		elif a.begins_with("--until="):
			sm.last = int(a.get_slice("=", 1))
		elif a.begins_with("--lag="):
			sm.lag = float(a.get_slice("=", 1))
		elif a.begins_with("--shots="):
			_shots = a.get_slice("=", 1)
		elif a.begins_with("--at="):
			_at = Array(a.get_slice("=", 1).split(",")).map(func(q: String) -> float: return float(q))
			_shot_only = true
		elif a.begins_with("--bench"):
			_bench = float(a.get_slice("=", 1)) if a.contains("=") else 0.0
		elif a.begins_with("--scale3d="):
			Settings.adaptive = false
			get_viewport().set_deferred("scaling_3d_scale", float(a.get_slice("=", 1)))
		elif a.begins_with("--every="):
			_shot_step = float(a.get_slice("=", 1))
	add_child(preload("res://scripts/fps_meter.gd").new(sm, _bench))
	if auto:
		sm.auto = true
		Engine.time_scale = speed
		Engine.physics_ticks_per_second = int(60 * maxf(1.0, minf(speed, 4.0)))
		Engine.max_physics_steps_per_frame = int(8 * maxf(1.0, speed))
		sm.last = maxi(sm.last, from) if sm.last != StoryManager.COUNT else sm.last
		in_game = true
		sm.start(from, stage)
		return
	to_menu()


func to_menu() -> void:
	get_tree().paused = false
	in_game = false
	Dialogue.stop()
	sm.leave()
	Hud.hide_play()
	Hud.fade(1.0, 0.3)
	await sm.use_forest()
	Hud.loading(1.0)
	sm._reset()
	sm.forest.fire.level = 1.0
	sm.forest.focus = cam
	cam.current = true
	_t = 0.0
	sm.ambience([["amb_night", -14.0], ["amb_wind", -20.0]])
	Sfx.music("menu", -9.0, 3.0)
	Hud.menu.open(false)
	Hud.fade(0.0, 2.0)


func play(i: int) -> void:
	Hud.menu.close()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	in_game = true
	if sm.forest:
		sm.forest.focus = sm.player.rig
	sm.start(i)


func pause() -> void:
	if not in_game or sm.busy or get_tree().paused:
		return
	get_tree().paused = true
	Hud.menu.open(true)


func _resume() -> void:
	Hud.menu.close()
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _on_finished() -> void:
	if sm.auto:
		print("[autoplay] готово, всего %d:%04.1f, реплик %d из %d" % [int(_total) / 60, fmod(_total, 60.0), Dialogue.spoken.size(), Dialogue.data.size()])
		var miss := Dialogue.data.keys().filter(func(id: String) -> bool: return not Dialogue.spoken.has(id))
		var asked := func(id: String) -> bool: return int(id.get_slice("_", 1)) > 70
		print("[autoplay] не прозвучали: ", " ".join(miss.filter(func(id: String) -> bool: return not asked.call(id))))
		print("[autoplay] не понадобились напоминания: ", " ".join(miss.filter(asked)))
		get_tree().quit()
		return
	to_menu()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_away = false
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_away = true
		if not sm.auto:
			pause()


func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("pause"):
		pause()
		get_viewport().set_input_as_handled()      # иначе то же нажатие дойдёт до меню и сразу закроет его


## Автопроверка: раз в минуту пишет, где игрок и какая цель; сцена заметно дольше положенного — зависание.
func _watch() -> void:
	if sm.scene == null or not is_instance_valid(sm.player):
		return
	var c := sm.scene.clock
	if int(c / 60.0) != _mark:
		_mark = int(c / 60.0)
		print("[watch] сцена %d %d мин: игрок %s, цель «%s», реплика %s" % [sm.index, _mark, sm.player.global_position.snapped(Vector3.ONE * 0.1), Hud._obj_key, Dialogue.current])
	if c > 540.0 + sm.lag * 20.0:
		printerr("[watch] ERROR сцена %d зависла" % sm.index)
		get_tree().quit(3)


func _process(dt: float) -> void:
	_total += dt
	if sm.auto:
		_watch()
	if not in_game and is_instance_valid(sm.forest):
		_t += dt
		var a := 0.55 + sin(_t * 0.045) * 0.28
		var p := Vector3(sin(a) * 7.4, 0, cos(a) * 7.4)
		p.y = sm.forest.height(p.x, p.z) + 1.25 + sin(_t * 0.31) * 0.05
		cam.look_at_from_position(p, Vector3(-1.4, sm.forest.height(0, 0) + 1.35, -1.6))
	if _shots != "" and sm.scene:
		_shoot()


## Съёмка для проверки: между кадрами отрисовка выключена, поэтому сцена проигрывается быстро даже без видеокарты.
func _shoot() -> void:
	var c := sm.scene.clock
	if _frames == 0:
		RenderingServer.render_loop_enabled = false
		if (_at.is_empty() and c - _shot_t >= _shot_step) or (not _at.is_empty() and c >= _at[0]):
			_shot_t = c
			_at.pop_front()
			_frames = 6
	else:
		RenderingServer.render_loop_enabled = true
		_frames -= 1
		if _frames == 0:
			get_viewport().get_texture().get_image().save_jpg("%s/%02d_%04d.jpg" % [_shots, sm.index, int(c)], 0.9)
			if _shot_only and _at.is_empty():
				get_tree().quit()
