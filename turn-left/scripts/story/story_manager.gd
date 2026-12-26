class_name StoryManager
extends Node3D
## Главный автомат: ведёт игру через 10 сцен, готовит карты и актёров, перезапускает с контрольной точки,
## сохраняет прогресс и печатает длительность каждой сцены.

signal finished
signal scene_started(i: int)

const COUNT := 10
const ROAD_SCENES := [1]
const PEOPLE := ["sabina", "jasur", "anora", "saman"]
const MUTANTS := ["mutant_a", "mutant_b", "mutant_c"]
## Всё, что появляется по ходу сцен. Загружается заранее: на Mac текстура, начатая во время тяжёлых кадров,
## может не успеть скопироваться в видеопамять и остаётся испорченной.
const KEEP_MODELS := ["vehicles/wagon/wagon", "vehicles/van/van", "vehicles/truck/truck", "characters/sabina/sabina_head", "props/pastic_torch_6v/pastic_torch_6v"]
const KEEP_IMAGES := ["beam_cookie", "flash_cookie", "nav_straight", "nav_left", "nav_left_near", "nav_arrived"]

var index := 0
var world: Node3D
var forest: ForestWorld
var road: RoadWorld
var player: Player
var temp: Node3D                    ## реквизит текущей сцены, удаляется вместе с ней
var scene: StoryScene
var cast: Dictionary = {}
var busy := false
var auto := false                   ## автопрохождение
var lag := 0.0                      ## сколько секунд бот медлит перед каждым делом
var last := COUNT                   ## на какой сцене остановиться (для проверки)
var _amb: Array[Node] = []
var _token := 0


func _ready() -> void:
	Dialogue.line_started.connect(_on_line)
	Dialogue.line_ended.connect(_on_line_end)


# --- карты ---

func use_forest() -> void:
	if is_instance_valid(forest):
		world = forest
		return
	await _drop_world()
	await _preload()
	forest = ForestWorld.new()
	add_child(forest)
	forest.progress.connect(_progress)
	await forest.build()
	world = forest
	_spawn_player()
	var h := forest.house.global_position + Vector3(0, House.FLOOR, 0)
	var hall := h + Vector3(-4.0, 0, 4.4)
	var kitchen := h + Vector3(3.0, 0, 1.6)
	await _warm_up(forest.ground(Vector3(0, 0, 7)), [[hall, PI * 1.25, true], [hall, PI * 0.25, false], [kitchen, PI * 1.25, true], [kitchen, PI * 0.25, false],
			[forest.ground(Vector3(3.4, 0, -182.0)), -1.14, false], [forest.ground(Vector3(5.2, 0, -200.0)), -2.97, true]])


func use_road(asphalt: bool, keep_scene := false) -> void:
	await _drop_world(keep_scene)
	await _preload()
	road = RoadWorld.new()
	road.asphalt = asphalt
	add_child(road)
	road.progress.connect(_progress)
	await road.build()
	world = road
	_spawn_player()
	var ahead := []
	for z: float in [-130.0, -240.0, -320.0]:
		var at := road.main_s(z)
		var v := road.main.dir(at)
		ahead.append([road.main.pos(at), atan2(-v.x, -v.z), false])
	var car := Car.new()
	road.add_child(car)
	car.lights(true)
	await _warm_up(road.main.pos(200.0), ahead, car)
	car.queue_free()


func _progress(v: float) -> void:
	Hud.loading(0.3 + 0.65 * v)


## Модели и картинки — в память. 3D на это время выключено: видеокарта занята только копированием.
func _preload() -> void:
	Settings.hold = true
	get_viewport().disable_3d = true
	Hud.loading(0.02)
	var list: Array = PEOPLE.map(func(n: String) -> String: return "characters/%s/%s" % [n, n])
	list.append_array(MUTANTS.map(func(n: String) -> String: return "characters/%s/%s" % [n, n]))
	list.append_array(KEEP_MODELS)
	for i in list.size():
		Mats.scene("res://assets/%s.gltf" % list[i])
		Hud.loading(0.02 + 0.28 * (i + 1) / list.size())
		await get_tree().process_frame
	for n: String in KEEP_IMAGES:
		Mats.tex("res://assets/decals/%s.png" % n)
	Npc.library()
	await get_tree().process_frame


## Несколько кадров под чёрным экраном: видеокарта готовит шейдеры леса, людей, фонаря и надписей до начала сцены.
## Камера обходит круг, чтобы в кадр попали костёр, палатки и машина, потом смотрит из мест, где света другие (views:
## [точка, поворот, с фонарём ли]); люди и машина переходят вместе с ней.
## На каждом месте первый кадр собирает шейдеры, следующие ими рисуют, поэтому ждём ровных кадров, но всего не дольше десяти секунд.
func _warm_up(at: Vector3, views: Array, car: Car = null) -> void:
	var crowd := Node3D.new()
	world.add_child(crowd)
	crowd.global_position = at + Vector3(0, 0, -3.5)
	var all := PEOPLE + MUTANTS
	for i in all.size():
		var m: Node3D = Mats.scene("res://assets/characters/%s/%s.gltf" % [all[i], all[i]]).instantiate()
		Npc.tune(m, all[i])
		m.position.x = (i - 3) * 0.7
		crowd.add_child(m)
	player.unmount(at)
	player.set_mode(Player.Mode.LOCKED)
	var cam := get_viewport().get_camera_3d()
	player.cam.current = true
	player.torch(true, true)
	get_viewport().disable_3d = false
	Hud.rehearse()
	var spots := range(4).map(func(i: int) -> Array: return [at, i * PI / 2.0, true]) + views
	var took := []
	var t0 := Time.get_ticks_msec()
	for i in spots.size():
		var v: Array = spots[i]
		player.teleport(v[0], v[1])
		player.torch(v[2], true)
		if i >= 4:
			crowd.global_transform = Transform3D(Basis(Vector3.UP, player.yaw), player.global_position + player.heading() * (4.5 if car else 1.8))
			if car:
				car.global_transform = crowd.global_transform
				car.beams.visible = i % 2 == 0     # на ровной дороге фары салон не задевают, на уклоне задевают
		var from := Time.get_ticks_msec()
		var shown := 0
		var even := 0
		while shown < 2 or (even < 3 and Time.get_ticks_msec() - t0 < 10000):
			var t := Time.get_ticks_msec()
			await get_tree().process_frame
			shown += 1
			even = even + 1 if Time.get_ticks_msec() - t < 60 else 0
		took.append(Time.get_ticks_msec() - from)
		Hud.loading(0.95 + 0.04 * (i + 1) / spots.size())
	print("[warm] %d мс, по точкам %s" % [Time.get_ticks_msec() - t0, took])
	player.torch(false, true)
	Hud.hide_play()
	Settings.hold = false
	crowd.queue_free()
	if is_instance_valid(cam):
		cam.current = true


func _drop_world(keep_scene := false) -> void:
	if keep_scene:
		ambience([])
	else:
		_clear_scene()
	cast.clear()
	for w: Node in [forest, road]:
		if is_instance_valid(w):
			w.queue_free()
	forest = null
	road = null
	world = null
	player = null
	await get_tree().process_frame
	await get_tree().process_frame


func _spawn_player() -> void:
	player = Player.new()
	player.world = world
	world.add_child(player)
	world.focus = player.rig
	if auto:
		player.bot = PlayerBot.new()


func npc(n: String) -> Npc:
	if cast.has(n) and is_instance_valid(cast[n]):
		return cast[n]
	var x: Npc = Mutant.new() if n.begins_with("mutant") else Npc.new()
	x.who = n
	x.world = world
	world.add_child(x)
	Dialogue.bind_head(n, x.head)
	cast[n] = x
	return x


func _clear_scene() -> void:
	if is_instance_valid(scene):
		scene.queue_free()
		remove_child(scene)
	scene = null
	if is_instance_valid(temp):
		temp.queue_free()
	temp = null
	Dialogue.stop()
	Hud.hide_play()
	Hud.bars(false, 0.1)
	ambience([])


## Фоновые петли: [[имя, дБ], ...]
func ambience(list: Array, fade := 2.5) -> void:
	for a in _amb:
		Sfx.stop(a, fade)
	_amb.clear()
	for e: Array in list:
		_amb.append(Sfx.loop(e[0], Sfx, e[1], fade))


# --- ход сюжета ---

func start(i: int, stage := 0) -> void:
	_token += 1
	var mine := _token
	index = i
	busy = true
	var tw := Hud.fade(1.0, 0.8 if scene else 0.3)
	await tw.finished
	if mine != _token:
		return
	Sfx.music("", 1.0)
	_clear_scene()
	if i in ROAD_SCENES:
		await use_road(true)
	else:
		await use_forest()
	if mine != _token:
		return
	Hud.loading(1.0)
	_reset()
	scene = (load("res://scripts/story/scene_%02d.gd" % i) as GDScript).new()
	scene.sm = self
	scene.P = player
	scene.W = forest
	scene.stage = stage
	scene.checkpoint = stage
	scene.done.connect(_on_done.bind(i))
	scene.failed.connect(_on_failed.bind(i))
	player.strayed.connect(scene._strayed)
	add_child(scene)
	busy = false
	Settings.current = i
	Settings.progress = maxi(Settings.progress, i)
	save()
	if stage == 0:
		Hud.chapter(i)
	scene_started.emit(i)
	scene.run()


## Автопроверка чужой прогресс не трогает.
func save() -> void:
	if not auto:
		Settings.save()


## Исходное состояние перед сценой: ничего не держим, никого не видно.
func _reset() -> void:
	temp = Node3D.new()
	temp.name = "Temp"
	world.add_child(temp)
	Sfx.muffle(20000.0, 0.1)
	_reset_player()
	for n: String in cast:
		_reset_npc(cast[n])
	if forest:
		_reset_forest()


func _reset_player() -> void:
	var p := player
	p.cine = false
	p.shake = 0.0
	p.trauma = 0.0
	p.npcs.clear()
	p.can_run = false
	p.can_light = true
	p.speed_mul = 1.0
	p.crouched = false
	p.lamp()
	p.torch(false, true)
	p.take_weapon("")
	p.cam.fov = 72.0
	p.cam.current = true
	p.unmount(Vector3(0, 3, 5), 0.0)
	p.set_mode(Player.Mode.LOCKED)
	if p.bot:
		p.bot.goto([])
		p.bot.hold.clear()
		p.bot.look = null
		p.bot.run = false


func _reset_npc(x: Npc) -> void:
	if not is_instance_valid(x):
		return
	if x.get_parent() != world:
		x.get_parent().remove_child(x)
		world.add_child(x)
	x.halt()
	x.process_mode = Node.PROCESS_MODE_INHERIT
	x.scared = false
	x.speed = 1.2
	x.can_run = true
	x.crumbs = false
	if x.has_meta("no_look"):
		x.remove_meta("no_look")
	if x is Mutant:
		(x as Mutant).reset()
	else:
		x.idle_clip = "idle1"
		x.walk_clip = "walk"
		x.steps_sound = "step_dirt"
	x.rig.shiver = 0.0
	x.rig.car_legs = 0.0
	x.rig.hide_head = false
	x.rig.hands_w = 0.0
	x.rig.grip = 0.0
	x.visible = false
	x.rig.look_weight = 1.0
	if x.torch:
		x.torch.visible = false
	Dialogue.bind_head(x.who, x.head)       # сцена могла привязать голос к другому месту


func _reset_forest() -> void:
	forest.open = ForestWorld.ZONES
	forest.track_from = 0.0
	forest.env.indoor(false, 0.01)
	forest.env.fog(1.0, 0.01)
	forest.car.reset()
	forest.tent_ours.visible = true
	forest.tent_ours.solid(true)
	forest.tent_ours.collapsed = false
	forest.tent_friends.collapsed = false
	forest.tent_ours.stage = 4
	forest.tent_friends.stage = 4
	forest.house.reset()
	forest.fallen_tree.rotation.z = 0.0


func _on_done(i: int) -> void:
	_note(i, scene.clock)
	if i >= last:
		Settings.current = 0
		save()
		finished.emit()
		return
	start(i + 1)


func _on_failed(reason: String, i: int) -> void:
	var mine := _token
	var back := scene.checkpoint
	_note(i, scene.clock, "неудача: " + reason)
	player.set_mode(Player.Mode.LOCKED)
	Sfx.play("sting_2", -2.0)
	Sfx.play("roar", -4.0)
	Hud.pulse(0.7)
	await Hud.fade(1.0, 0.35).finished
	Hud.hide_play()
	Hud.center_text(reason, 1.6)
	await get_tree().create_timer(2.6, false).timeout
	if mine == _token:
		start(i, back)


func restart() -> void:
	start(index, scene.checkpoint if scene else 0)


func leave() -> void:
	_token += 1
	_clear_scene()
	Sfx.music("", 1.0)


func _note(i: int, sec: float, extra := "") -> void:
	print("[story] сцена %d: %d:%04.1f %s" % [i, int(sec) / 60, fmod(sec, 60.0), extra])


# --- жесты и взгляды во время реплик ---

func _on_line(id: String, who: String) -> void:
	var tag: String = Dialogue.data[id].get("tag", "")
	if player.bot and cast.has(who) and who != "saman" and is_instance_valid(cast[who]):
		player.bot.face = cast[who].head
	for n: String in cast:
		var x: Npc = cast[n]
		if not is_instance_valid(x) or not x.visible or x is Mutant or x.has_meta("no_look"):
			continue
		if n == who:
			x.speak(true, tag)
			x.look(player.cam if randf() < 0.6 else _other(n))
		elif who == "saman":
			x.look(player.cam)
		elif cast.has(who) and is_instance_valid(cast[who]) and cast[who].visible:
			x.look(cast[who].head)


func _on_line_end(who: String) -> void:
	if cast.has(who) and is_instance_valid(cast[who]):
		(cast[who] as Npc).speak(false)


func _other(n: String) -> Node3D:
	var all: Array = []
	for k: String in cast:
		if k != n and k != "saman" and is_instance_valid(cast[k]) and cast[k].visible and not cast[k] is Mutant:
			all.append(cast[k].head)
	return all.pick_random() if not all.is_empty() else player.cam
