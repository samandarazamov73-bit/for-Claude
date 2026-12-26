class_name Driver
extends Node
## Езда: машина идёт по осевой линии, игрок рулит в пределах полосы и управляет скоростью. Помощник держит полосу.

var road: RoadWorld
var car: Car
var player: Player
var path: RoadWorld.RoadPath
var s := 0.0
var lat := 1.6
var lane := 1.6                     ## куда мягко возвращает
var lat_max := 3.0
var speed := 0.0
var cruise := 14.0
var min_speed := 7.0
var max_speed := 18.0
var active := true
var input_on := true
var looping := true                 ## перескок на период назад, пока сюжет не готов
var forced_brake := false
var swerve := 0.0                   ## внешний увод руля (финал)
var steer := 0.0
var gravel := false
var _yaw := 0.0
var _engine: Node
var _tires: Node
var _bump := 0.0
var _t := 0.0
var _skid_t := 0.0
var _y := 0.0
var _pitch := 0.0


func _ready() -> void:
	process_priority = -10


func start(at_z: float) -> void:
	path = road.main
	s = road.main_s(at_z)
	_engine = Sfx.loop("car_drive", car, -13.0, 1.5, 30.0)
	_tires = Sfx.loop("tires_gravel" if gravel else "tires_asphalt", car, -14.0, 1.5, 30.0)
	_apply(0.0, true)


func quiet(time := 1.0) -> void:
	Sfx.stop(_engine, time)
	Sfx.stop(_tires, time)
	_engine = null
	_tires = null


func switch_to(p: RoadWorld.RoadPath, at: float) -> void:
	path = p
	s = at
	if not gravel:
		gravel = true
		Sfx.stop(_tires, 0.5)
		_tires = Sfx.loop("tires_gravel", car, -9.0, 0.5, 30.0)


func pressed(a: String) -> bool:
	return input_on and player.held(a)


func _process(dt: float) -> void:
	if not active or car == null:
		return
	_t += dt
	var turn := 0.0
	if pressed("move_left"):
		turn -= 1.0
	if pressed("move_right"):
		turn += 1.0
	steer = move_toward(steer, turn, dt * 3.2)
	var want := cruise
	if pressed("move_forward"):
		want = max_speed
	elif pressed("move_back"):
		want = min_speed
	if forced_brake:
		want = 0.0
	car.brake = speed > want + 0.4
	speed = move_toward(speed, want, dt * (6.5 if forced_brake or pressed("move_back") else 2.2))
	s += speed * dt
	if looping and path == road.main and path.pos(s).z < -100.0 - RoadWorld.L:
		s = road.main_s(path.pos(s).z + RoadWorld.L)
		road.scatter.track(path.pos(s), true)
	lat += (steer * 2.6 + swerve) * dt * clampf(speed / 9.0, 0.0, 1.3)
	if absf(steer) < 0.1 and absf(swerve) < 0.05:
		lat = lerpf(lat, lane, 1.0 - exp(-dt * 0.75))
	if absf(lat) > lat_max:
		lat = clampf(lat, -lat_max, lat_max)
		_bump = maxf(_bump, 0.5)
		if speed > 5.0 and _t - _skid_t > 1.2:
			_skid_t = _t
			Sfx.play("rustle", -8.0, 0.1)
	_apply(dt)


func _apply(dt: float, snap := false) -> void:
	var p := path.pos(s)
	var d := path.dir(s)
	var r := Vector3(-d.z, 0, d.x)
	var ahead := path.dir(s + 9.0)
	var curve := d.cross(ahead).y
	var yaw := atan2(-d.x, -d.z) - (steer * 0.075 + clampf(swerve * 0.05, -0.2, 0.2)) * clampf(speed / 9.0, 0.0, 1.0)
	_yaw = yaw if snap else lerp_angle(_yaw, yaw, 1.0 - exp(-dt * 6.0))
	var rough := 1.0 if gravel else 0.22
	var k := clampf(speed / 10.0, 0.0, 1.4) * rough
	_bump = move_toward(_bump, 0.0, dt * 1.6)
	var amp := k + _bump
	var pos := p + r * lat
	pos.y += (sin(_t * 13.0) + sin(_t * 21.7 + 1.0)) * 0.0045 * amp
	car.global_position = pos
	var gy := path.pos(s + 1.5).y - path.pos(s - 1.5).y
	_pitch = lerpf(_pitch, atan2(gy, 3.0) - (0.022 if car.brake else 0.0), 1.0 if snap else 1.0 - exp(-dt * 5.0))
	car.global_rotation = Vector3(_pitch + sin(_t * 9.0) * 0.0022 * amp, _yaw, -curve * 0.1 - steer * 0.012 + sin(_t * 7.3) * 0.004 * amp)
	car.speed = speed
	car.steer = clampf(-curve * 2.2 + steer * 0.45 + swerve * 0.12, -1.0, 1.0)
	player.shake = amp * 0.09
	if is_instance_valid(_engine):
		_engine.set("pitch_scale", 0.72 + speed / 38.0)
	if is_instance_valid(_tires):
		_tires.set("pitch_scale", 0.6 + speed / 34.0)
		_tires.set("volume_db", lerpf(-34.0, -8.0 if gravel else -13.0, clampf(speed / 9.0, 0.0, 1.0)))
