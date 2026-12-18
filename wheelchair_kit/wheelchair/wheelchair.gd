extends CharacterBody3D
## Электроколяска с героем, вид с сиденья (от первого лица), — последняя версия из «The Last Shake».
## Модель — wheelchair.glb (коляска с сидящим героем), пульт и движение ручки с кистью — chair_model.gd,
## звуки — папка sfx/. Всё лежит в одной папке wheelchair/: её можно скопировать в любой проект Godot 4.
##
## Как ездит (как настоящая электроколяска с джойстиком):
## - пять скоростей (4 … 14 км/ч), назад — 45 % от скорости вперёд;
## - мотор разгоняет плавно, тормозит сильнее; отпустил ручку — электромагнитные тормоза щёлкают,
##   стоящая коляска не катится;
## - разворот на месте, на скорости поворачивает медленнее;
## - передние колёсики при смене направления разворачиваются (лёгкое рысканье);
## - на склоне под горку чуть разгоняется, в горку чуть тормозит;
## - не скользит вдоль стен: врезалась — остановилась с ударом;
## - не разворачивается, если подножкой или колесом заденет стену.
##
## Управление: W/S или стрелки — вперёд/назад, A/D — поворот, мышь — смотреть, R/Q (или +/−, колесо мыши) —
## скорость, F — фонарь, H — сигнал, V — вид со стороны. Геймпад: левый стик — ехать, правый — смотреть.

signal speed_changed(level: int, count: int)   ## level — 0 … 4
signal bumped(strength: float)                ## врезалась (скорость удара, м/с)

const SPEEDS := [1.1, 1.75, 2.4, 3.1, 3.9]     # м/с: 4,0 · 6,3 · 8,6 · 11,2 · 14,0 км/ч
const REVERSE := 0.45
const ACCEL := 0.8          # м/с² на самой медленной скорости; на быстрых разгоняется сильнее
const BRAKE := 1.8
const YAW_MAX := 1.35
const YAW_ACC := 7.0
const YAW_STOP := 11.0
const RADIUS := 0.36
const FRONT := 0.75         # от центра коляски до переднего края подножки
const HEAD_POS := Vector3(0, 1.19, 0.20)     # глаза героя над моделью коляски
const ChairModel = preload("chair_model.gd")
const MOUSE_SENS := 0.0024
# коробки столкновений (м, в осях коляски): коляска с колёсами и ноги с подножкой впереди.
# Начинаются в 6 см над полом, как настоящая подножка: пороги проходят под ними.
const CLEAR := 0.06
const BODY_HALF_W := 0.36
const BODY_Z := Vector2(-0.30, 0.40)
const LEGS_HALF_W := 0.23
const LEGS_Z := Vector2(-FRONT, -0.30)
const TORCH_ENERGY := 5.0
const CHAIR_LAYER := 2       # видимый слой самой коляски: в луче фонаря она не отбрасывает тень

## С чем сталкивается коляска (слои физики).
@export_flags_3d_physics var world_mask := 1
## Слой самой коляски.
@export_flags_3d_physics var chair_layer := 2
## Чувствительность мыши (1 — как в игре).
@export var mouse_sens := 1.0
## Захватывать мышь при старте.
@export var capture_mouse := true
## Скорость при старте: 0 … 4.
@export_range(0, 4) var speed_level := 2

var chair_model
var v := 0.0                 # скорость вперёд, м/с
var w := 0.0                 # скорость поворота, рад/с
var caster := 0.0
var caster_kick := 0.0
var last_dir := 1.0
var head: Node3D
var cam: Camera3D
var chair: Node3D
var stick: Node3D
var look_yaw := 0.0
var look_pitch := -0.08
var look_idle := 0.0
var shake := 0.0
var _lean := 0.0
var torch: SpotLight3D
var torch_on := false
var _torch_flick := 0.0
var _torch_next := 60.0
var t := 0.0
var braked := true
var locked := false                   ## true — мышь не крутит взгляд (сцена, меню)
var view_offset := Transform3D.IDENTITY   ## смещение/наклон камеры (удар, тряска) — для своих сцен
var input_override = null             ## Vector2(вперёд, поворот) вместо клавиш — для своих сцен; null — клавиши
var third_person := false             ## вид со стороны (V)
var _tp_yaw := 2.6
var _tp_pitch := -0.32
var _tp_dist := 2.3
var _boxes: Array[CollisionShape3D] = []
var motor: AudioStreamPlayer
var wheels: AudioStreamPlayer
var _sfx_dir := ""
var _sfx_cache := {}


func _ready() -> void:
	_ensure_input()
	_sfx_dir = (get_script() as Script).resource_path.get_base_dir().path_join("sfx")
	collision_layer = chair_layer
	collision_mask = world_mask
	floor_max_angle = deg_to_rad(20.0)
	floor_snap_length = 0.12
	floor_stop_on_slope = true
	floor_constant_speed = true
	safe_margin = 0.02
	platform_on_leave = CharacterBody3D.PLATFORM_ON_LEAVE_DO_NOTHING
	# опора на пол: капсула посередине переезжает пороги, как колёса
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.3
	cs.shape = cap
	cs.position = Vector3(0, 0.65, 0)
	add_child(cs)
	_boxes.append(_collision_box(BODY_HALF_W, BODY_Z, CLEAR, 1.3))
	_boxes.append(_collision_box(LEGS_HALF_W, LEGS_Z, CLEAR, 0.75))
	# Камера не дочерняя у физики: её ставят каждый кадр отрисовки по сглаженному положению коляски и взгляду
	# мыши, поэтому взгляд плавный при любой частоте кадров.
	head = Node3D.new()
	head.top_level = true
	head.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(head)
	cam = Camera3D.new()
	cam.fov = 74.0
	cam.near = 0.02
	cam.far = 400.0
	head.add_child(cam)
	cam.current = true
	_build_chair()
	_build_torch()
	motor = _loop_player("motor_loop", -80.0)
	wheels = _loop_player("wheels_loop", -80.0)
	if chair_model:
		chair_model.set_speed(speed_level)
	speed_changed.emit.call_deferred(speed_level, SPEEDS.size())
	if capture_mouse and DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Клавиши и геймпад, если в проекте таких действий ещё нет (те же, что в игре).
static func _ensure_input() -> void:
	var keys := {
		"drive_forward": [KEY_W, KEY_UP], "drive_back": [KEY_S, KEY_DOWN], "turn_left": [KEY_A, KEY_LEFT],
		"turn_right": [KEY_D, KEY_RIGHT], "flashlight": [KEY_F], "horn": [KEY_H],
		"speed_up": [KEY_EQUAL, KEY_KP_ADD, KEY_R], "speed_down": [KEY_MINUS, KEY_KP_SUBTRACT, KEY_Q],
		"view_toggle": [KEY_V],
	}
	var joy := {"flashlight": JOY_BUTTON_X, "horn": JOY_BUTTON_Y, "speed_up": JOY_BUTTON_RIGHT_SHOULDER,
		"speed_down": JOY_BUTTON_LEFT_SHOULDER, "view_toggle": JOY_BUTTON_BACK}
	var axes := [["drive_forward", JOY_AXIS_LEFT_Y, -1.0], ["drive_back", JOY_AXIS_LEFT_Y, 1.0],
		["turn_left", JOY_AXIS_LEFT_X, -1.0], ["turn_right", JOY_AXIS_LEFT_X, 1.0]]
	for a in keys:
		if InputMap.has_action(a):
			continue
		InputMap.add_action(a, 0.2)
		for k in keys[a]:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event(a, ev)
		if joy.has(a):
			var jb := InputEventJoypadButton.new()
			jb.button_index = joy[a]
			InputMap.action_add_event(a, jb)
		for pair in axes:
			if pair[0] == a:
				var jm := InputEventJoypadMotion.new()
				jm.axis = pair[1]
				jm.axis_value = pair[2]
				InputMap.action_add_event(a, jm)
		if a == "speed_up" or a == "speed_down":
			var wheel := InputEventMouseButton.new()
			wheel.button_index = MOUSE_BUTTON_WHEEL_UP if a == "speed_up" else MOUSE_BUTTON_WHEEL_DOWN
			InputMap.action_add_event(a, wheel)


func _collision_box(half_w: float, z: Vector2, y0: float, y1: float) -> CollisionShape3D:
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(half_w * 2.0, y1 - y0, z.y - z.x)
	cs.shape = bs
	cs.position = Vector3(0.0, (y0 + y1) * 0.5, (z.x + z.y) * 0.5)
	add_child(cs)
	return cs


## Задели бы коробки коляски что-нибудь (стену, мебель, дверь) в положении xf.
func _overlaps(xf: Transform3D) -> bool:
	var space := get_world_3d().direct_space_state
	for cs in _boxes:
		var q := PhysicsShapeQueryParameters3D.new()
		q.shape = cs.shape
		q.transform = xf * cs.transform
		q.collision_mask = collision_mask
		q.exclude = [get_rid()]
		if not space.intersect_shape(q, 1).is_empty():
			return true
	return false


# ------------------------------------------------------------------------------ звуки
## Звук из папки sfx/ (петля — зациклена целиком).
func sfx(sound: String, loop := false) -> AudioStream:
	var key := sound + ("#l" if loop else "")
	if _sfx_cache.has(key):
		return _sfx_cache[key]
	var s: AudioStreamWAV = load(_sfx_dir.path_join(sound + ".wav"))
	if loop and s:
		s = s.duplicate()
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = int(s.get_length() * s.mix_rate)
	_sfx_cache[key] = s
	return s


## Звук один раз из точки на коляске (local — в осях коляски).
func play_at(sound: String, local: Vector3, vol_db := 0.0, pitch := 1.0, max_dist := 25.0) -> void:
	var p := AudioStreamPlayer3D.new()
	p.stream = sfx(sound)
	p.volume_db = vol_db
	p.pitch_scale = pitch
	p.max_distance = max_dist
	p.unit_size = 3.0
	add_child(p)
	p.position = local
	p.finished.connect(p.queue_free)
	p.play()


func _loop_player(sound: String, vol: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = sfx(sound, true)
	p.volume_db = vol
	add_child(p)
	p.play()
	return p


# ------------------------------------------------------------------------------ модель
func _build_chair() -> void:
	chair = Node3D.new()
	chair.name = "Chair"
	add_child(chair)
	chair_model = ChairModel.new()
	if chair_model.build(chair):
		stick = Node3D.new()       # джойстик — часть модели (chair_model.stick)
		chair.add_child(stick)
		return
	push_error("коляска: нет модели wheelchair.glb рядом с chair_model.gd")
	chair_model = null
	stick = Node3D.new()
	chair.add_child(stick)


# ------------------------------------------------------------------------------ управление
func _unhandled_input(event: InputEvent) -> void:
	if get_tree().paused:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not locked:
		if third_person:
			_tp_yaw -= event.relative.x * MOUSE_SENS * mouse_sens
			_tp_pitch = clampf(_tp_pitch - event.relative.y * MOUSE_SENS * mouse_sens, -1.3, 0.35)
		else:
			look_yaw = clamp(look_yaw - event.relative.x * MOUSE_SENS * mouse_sens, -2.1, 2.1)
			look_pitch = clamp(look_pitch - event.relative.y * MOUSE_SENS * mouse_sens, -1.25, 1.0)
			look_idle = 0.0
	elif event is InputEventMouseButton and event.pressed and capture_mouse \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and event.button_index == MOUSE_BUTTON_LEFT:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if third_person and event is InputEventMouseButton and event.pressed \
			and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		_tp_dist = clampf(_tp_dist + (-0.2 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 0.2), 1.2, 6.0)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("speed_up"):
		set_speed_level(speed_level + 1)
	elif event.is_action_pressed("speed_down"):
		set_speed_level(speed_level - 1)
	elif event.is_action_pressed("horn"):
		play_at("horn", Vector3(0, 0.8, 0), -6.0, 1.0, 30.0)
	elif event.is_action_pressed("flashlight") and not (event is InputEventKey and (event.ctrl_pressed or event.meta_pressed)):
		set_torch(not torch_on)
	elif event.is_action_pressed("view_toggle"):
		third_person = not third_person


## Скорость 0 … 4: лампочки на пульте и писк кнопки.
func set_speed_level(level: int) -> void:
	var nl: int = clampi(level, 0, SPEEDS.size() - 1)
	var up: bool = nl >= speed_level
	speed_level = nl
	if chair_model:
		chair_model.set_speed(speed_level)
	play_at("button", Vector3(0.27, 0.8, 0), -14.0, 1.4 if up else 1.2, 4.0)
	speed_changed.emit(speed_level, SPEEDS.size())


## Ручка джойстика: x — вперёд (+) / назад (−), y — вправо (+) / влево (−).
func joystick() -> Vector2:
	if input_override != null:
		return input_override
	var thr: float = Input.get_action_strength("drive_forward") - Input.get_action_strength("drive_back")
	var st: float = Input.get_action_strength("turn_right") - Input.get_action_strength("turn_left")
	var right := Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))
	if right.length() > 0.2:
		look_yaw = clamp(look_yaw - right.x * 0.04, -2.1, 2.1)
		look_pitch = clamp(look_pitch - right.y * 0.03, -1.25, 1.0)
		look_idle = 0.0
	return Vector2(thr, st)


func _physics_process(dt: float) -> void:
	t += dt
	var j := joystick()
	var vmax: float = SPEEDS[speed_level]
	var vt: float = j.x * vmax * (REVERSE if j.x < 0.0 else 1.0)
	# мотор: разгоняет мягко, тормозит сильнее (и когда ручку повели в другую сторону); на быстрых скоростях
	# разгон и остановка резче: пятая скорость — 14 км/ч примерно за 2 с, остановка примерно за 1 с
	var acc: float = maxf(ACCEL, vmax * 0.55)
	var brk: float = maxf(BRAKE, vmax * 1.1)
	var a: float = acc if (absf(vt) > absf(v) and signf(vt) == signf(v)) or absf(v) < 0.02 else brk
	if abs(j.x) < 0.05:
		a = brk
	v = move_toward(v, vt, a * dt)
	var turn_scale: float = 1.0 - 0.55 * clamp(abs(v) / SPEEDS[-1], 0.0, 1.0)
	var wt: float = -j.y * YAW_MAX * turn_scale * (0.75 if speed_level < 1 else 1.0)
	# поворот быстро отвечает на клавиши и сразу прекращается, когда их отпустили
	w = move_toward(w, wt, (YAW_ACC if absf(wt) > absf(w) and signf(wt) == signf(w) else YAW_STOP) * dt)
	# передние колёсики разворачиваются, когда меняется направление движения
	var dir: float = signf(v) if absf(v) > 0.05 else last_dir
	if dir != last_dir:
		caster_kick = randf_range(-1.0, 1.0) * 0.5
		last_dir = dir
	caster = lerp(caster, caster_kick, 6.0 * dt)
	caster_kick = move_toward(caster_kick, 0.0, 1.5 * dt)
	var yaw_rate: float = w + caster * 0.35 * clampf(absf(v) * 2.0, 0.0, 1.0)
	var turn: float = yaw_rate * dt
	if absf(turn) > 0.00001:
		# не заводить подножку или колесо в стену или мебель
		var turned := global_transform.rotated_local(Vector3.UP, turn)
		if not _overlaps(turned) or _overlaps(global_transform):
			global_transform = turned
		else:
			w = 0.0
			caster = 0.0
			caster_kick = 0.0
	# тормоза
	var moving: bool = abs(v) > 0.02 or abs(w) > 0.02 or j.length() > 0.05
	if moving and braked:
		braked = false
		play_at("brake_release", Vector3(0, 0.3, 0), -12.0, 1.0, 6.0)
	elif not moving and not braked:
		braked = true
		play_at("brake_engage", Vector3(0, 0.3, 0), -14.0, 1.0, 6.0)
	var fwd := -global_transform.basis.z
	# склон: под горку чуть разгоняется (только пока едешь; тормоза держат стоящую коляску)
	if is_on_floor() and not braked:
		var n := get_floor_normal()
		v += 9.81 * n.dot(fwd) * 0.3 * dt
	var vel := fwd * v
	if is_on_floor():
		velocity = Vector3(vel.x, min(velocity.y, 0.0), vel.z)
	else:
		velocity = Vector3(vel.x, velocity.y - 9.81 * dt, vel.z)
	var before := global_position
	move_and_slide()
	# врезалась: остановка с ударом, а не скольжение вдоль стены
	for i in get_slide_collision_count():
		var c: KinematicCollision3D = get_slide_collision(i)
		var nrm := c.get_normal()
		if abs(nrm.y) > 0.6:
			continue
		var into: float = -nrm.dot(fwd * signf(v))
		if into > 0.45 and abs(v) > 0.25:
			var hit: float = abs(v)
			v *= 0.1
			shake = clamp(hit * 0.025, 0.004, 0.05)
			play_at("bump", Vector3(0, 0.4, -FRONT if v > 0.0 else RADIUS), linear_to_db(clamp(hit / 1.6, 0.15, 1.0)), randf_range(0.9, 1.1), 18.0)
			bumped.emit(hit)
			break
		elif into > 0.2:
			v *= 0.85
	var moved: Vector3 = (global_position - before) / maxf(dt, 0.0001)
	_update_sound(moved.length())
	_update_view(dt)


func _update_sound(spd: float) -> void:
	var load_f: float = clamp(abs(v) / SPEEDS[-1] + abs(w) * 0.25, 0.0, 1.2)
	motor.volume_db = lerp(motor.volume_db, -60.0 if load_f < 0.02 else linear_to_db(0.16 + 0.5 * load_f) - 6.0, 0.2)
	motor.pitch_scale = 0.75 + 0.55 * clamp(abs(v) / SPEEDS[-1], 0.0, 1.0) + 0.15 * abs(w)
	var roll: float = clamp(spd / SPEEDS[-1], 0.0, 1.0)
	wheels.volume_db = lerp(wheels.volume_db, -60.0 if roll < 0.02 else linear_to_db(0.1 + 0.6 * roll) - 4.0, 0.2)
	wheels.pitch_scale = 0.8 + 0.4 * roll


func _update_view(dt: float) -> void:
	look_idle += dt
	if look_idle > 2.5 and abs(v) > 0.3:
		look_yaw = lerp(look_yaw, 0.0, 1.2 * dt)
	var vib: float = clamp(abs(v) / SPEEDS[-1], 0.0, 1.0)
	shake = move_toward(shake, 0.0, 0.12 * dt)
	chair.rotation.z = sin(t * 17.0) * 0.002 * vib
	if chair_model:
		chair_model.set_input(joystick().x, joystick().y, dt)


# ------------------------------------------------------------------------------ фонарь
## Фонарь (F): у груди справа, тёплый круглый луч чуть ниже взгляда, с тенями. Сама коляска в нём тени
## не отбрасывает.
func _build_torch() -> void:
	for n in chair.find_children("*", "GeometryInstance3D", true, false):
		n.layers = CHAIR_LAYER
	torch = SpotLight3D.new()
	torch.top_level = true
	torch.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	torch.light_color = Color(1.0, 0.9, 0.74)
	torch.light_energy = TORCH_ENERGY
	torch.light_specular = 0.4
	torch.light_volumetric_fog_energy = 1.2
	torch.spot_range = 32.0
	torch.spot_attenuation = 1.0
	torch.spot_angle = 24.0
	torch.spot_angle_attenuation = 0.8
	torch.shadow_enabled = true
	torch.shadow_bias = 0.05
	torch.shadow_normal_bias = 1.2
	torch.shadow_blur = 1.4
	torch.shadow_caster_mask = 0xFFFFF & ~CHAIR_LAYER
	torch.light_cull_mask = 0xFFFFF
	torch.visible = false
	add_child(torch)


func set_torch(on: bool) -> void:
	torch_on = on
	torch.visible = on
	play_at("switch", HEAD_POS + Vector3(0.16, -0.25, -0.1), -16.0, 1.5, 4.0)
	if on:
		_update_torch(1.0)


func _update_torch(dt: float) -> void:
	# фонарь у груди справа, светит туда, куда смотришь, чуть ниже взгляда
	var eye: Transform3D = _eye(get_global_transform_interpolated())
	torch.global_transform = eye * Transform3D(Basis(Vector3.RIGHT, -0.14), Vector3(0.18, -0.25, -0.1))
	# старая батарейка: изредка лампочка на миг тускнеет и мигает
	_torch_next -= dt
	if _torch_next <= 0.0:
		_torch_flick = randf_range(0.25, 0.7)
		_torch_next = randf_range(50.0, 140.0)
	if _torch_flick > 0.0:
		_torch_flick -= dt
		torch.light_energy = TORCH_ENERGY * (randf_range(0.15, 0.9) if _torch_flick > 0.0 else 1.0)


# ------------------------------------------------------------------------------ камера
## Глаза героя при положении коляски xf (с учётом взгляда мышью).
func _eye(xf: Transform3D) -> Transform3D:
	return xf * Transform3D(Basis.from_euler(Vector3(look_pitch, look_yaw, 0.0)), HEAD_POS)


func _process(dt: float) -> void:
	var xf: Transform3D = get_global_transform_interpolated()
	if third_person:
		# вид со стороны: камера облетает коляску (мышь — вокруг, колесо — ближе/дальше)
		var center: Vector3 = xf * Vector3(0, 0.75, 0)
		var off: Vector3 = xf.basis * (Basis.from_euler(Vector3(_tp_pitch, _tp_yaw, 0.0)) * Vector3(0, 0, _tp_dist))
		head.global_transform = Transform3D(Basis.IDENTITY, center + off).looking_at(center, Vector3.UP)
		cam.position = Vector3.ZERO
		cam.rotation = Vector3.ZERO
	else:
		# каждый кадр: последний взгляд мышью и положение коляски между шагами физики
		head.global_transform = _eye(xf) * view_offset
		var vib: float = clamp(abs(v) / SPEEDS[-1], 0.0, 1.0)
		cam.position = Vector3(randf_range(-1, 1) * shake, sin(t * 23.0) * 0.0018 * vib + randf_range(-1, 1) * shake, 0.0)
		# живой человек, а не штатив: медленное дыхание и чуть наклон головы в поворотах (меньше градуса)
		_lean = lerpf(_lean, -w * 0.011, minf(1.0, dt * 4.0))
		cam.rotation = Vector3(sin(t * 1.45) * 0.0022 + sin(t * 0.37) * 0.0012, sin(t * 0.61) * 0.0015, _lean)
	if torch_on:
		_update_torch(dt)


## Плавно повернуть взгляд к точке (k — доля за вызов, 1 — сразу).
func aim_at(p: Vector3, k := 1.0) -> void:
	var eye: Vector3 = global_transform * HEAD_POS
	var d: Vector3 = global_transform.basis.inverse() * (p - eye)
	if d.length() < 0.01:
		return
	var yaw: float = clampf(atan2(-d.x, -d.z), -2.1, 2.1)
	var pitch: float = clampf(atan2(d.y, Vector2(d.x, d.z).length()), -1.25, 1.0)
	look_yaw = lerp_angle(look_yaw, yaw, clampf(k, 0.0, 1.0))
	look_pitch = lerpf(look_pitch, pitch, clampf(k, 0.0, 1.0))
	look_idle = 0.0


## Куда смотрит камера.
func view_dir() -> Vector3:
	return -cam.global_transform.basis.z
