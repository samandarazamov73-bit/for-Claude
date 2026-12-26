class_name Mutant
extends Npc
## Чужак: патрулирует по точкам, прислушивается, замечает игрока, садится в машину и уезжает.

signal spotted

var patrol_points: Array = []
var hunting := false                ## идёт ли проверка «видит ли он игрока»
var alarm := 0.0                    ## 0..1, при 1 — заметил
var player: Player
var sniffing := false
var voice := true
var _pi := 0
var _wait := 0.0
var _say := randf_range(1.0, 5.0)


func _ready() -> void:
	walk_clip = {"mutant_a": "walk_hurt", "mutant_b": "walk_drunk", "mutant_c": "walk_slow"}.get(who, "walk_slow")
	run_clip = "run_hurt"
	idle_clip = "drunk" if who == "mutant_b" else "idle_angry"
	steps_sound = "step_heavy"
	step_db = -7.0
	speed = 0.95
	super()


func patrol(pts: Array) -> void:
	patrol_points = pts
	_pi = 0
	if not pts.is_empty():
		go(pts[0], 0.4)


func hold(c := "") -> void:
	patrol_points = []
	halt(c)


func _process(dt: float) -> void:
	super(dt)
	if voice:
		_say -= dt
		if _say < 0.0:
			_say = randf_range(3.5, 8.0)
			Sfx.play_at("growl" if randf() < 0.6 else "grunt", head.global_position, -3.0, 5.0, 0.12)
	if not patrol_points.is_empty() and not moving:
		_wait -= dt
		if _wait <= 0.0:
			_wait = randf_range(1.2, 3.0)
			_pi = (_pi + 1) % patrol_points.size()
			go(patrol_points[_pi], 0.4)
	if hunting and player:
		_watch(dt)


## Свет и движение выдают игрока, приседание и укрытие прячут. hidden приходит от сцены (за деревом или нет).
var player_hidden := false


func _watch(dt: float) -> void:
	var v := player.eye() - head.global_position
	var d := v.length()
	var front := global_basis.z.dot(v / maxf(d, 0.1))
	var risk := 0.0
	if player.light_on:
		risk += 1.6
	if not player_hidden:
		risk += 0.75 if d < 26.0 else 0.0
	if player.flat_speed() > 0.35:
		risk += (0.3 if player.crouched else 0.85) * clampf(1.6 - d / 14.0, 0.25, 1.4)
	if front < -0.2 and d > 5.0:
		risk *= 0.45
	alarm = clampf(alarm + (risk - 0.22) * dt * 0.62, 0.0, 1.0)
	if alarm >= 1.0:
		hunting = false
		spotted.emit()


## Подойти к машине, сесть (исчезнуть внутри).
func board(car: Car, at: Vector3, door := "") -> void:
	patrol_points = []
	hunting = false
	go(at, 0.5)
	await arrived
	if door != "":
		car.door(door, 55.0, 0.5)
	await get_tree().create_timer(0.7, false).timeout
	visible = false
	voice = false
	process_mode = Node.PROCESS_MODE_DISABLED
	if door != "":
		car.door(door, 0.0, 0.4)
	else:
		Sfx.play_at("car_door_muffled", car.global_position, 0.0, 6.0)
