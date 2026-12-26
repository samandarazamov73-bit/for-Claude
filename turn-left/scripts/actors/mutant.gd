class_name Mutant
extends Npc
## Чужак: патрулирует по точкам, прислушивается, замечает игрока, садится в машину и уезжает.

signal spotted

var patrol_points: Array = []
var hunting := false                ## идёт ли проверка «видит ли он игрока»
var alarm := 0.0                    ## 0..1, при 1 — заметил
var player: Player
var player_hidden := false          ## игрок за деревом; решает сцена
var voice := true
var _pi := 0
var _wait := 0.0
var _say := randf_range(1.0, 5.0)
var _ride: Car                      ## к какой машине идёт садиться
var _ride_door := ""


func _ready() -> void:
	walk_clip = {"mutant_a": "walk_hurt", "mutant_b": "walk_drunk", "mutant_c": "walk_slow"}.get(who, "walk_slow")
	run_clip = "run_hurt"
	idle_clip = "drunk" if who == "mutant_b" else "idle_angry"
	steps_sound = "step_heavy"
	step_db = -7.0
	speed = 0.95
	super()


## Забыть всё, что делал в прошлой сцене.
func reset() -> void:
	_ride = null
	patrol_points = []
	hunting = false
	speed = 0.95
	torch_sweep = 0.0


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
	if _ride and not moving:
		_get_in()
		return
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


## Свет и движение выдают игрока, приседание и укрытие прячут.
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


## Подойти к машине и сесть (исчезнуть внутри).
func board(car: Car, at: Vector3, door := "") -> void:
	patrol_points = []
	hunting = false
	go(at, 0.5)
	_ride = car
	_ride_door = door
	_wait = 0.7


## Дошёл до машины: открыть дверь, через мгновение оказаться внутри.
func _get_in() -> void:
	if _wait == 0.7 and _ride_door != "":
		_ride.door(_ride_door, 55.0, 0.5)
	_wait -= get_process_delta_time()
	if _wait > 0.0:
		return
	if _ride_door != "":
		_ride.door(_ride_door, 0.0, 0.4)
	else:
		Sfx.play_at("car_door_muffled", _ride.global_position, 0.0, 6.0)
	_ride = null
	visible = false
	voice = false
	process_mode = Node.PROCESS_MODE_DISABLED
