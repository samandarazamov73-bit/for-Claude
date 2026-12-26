class_name Player
extends CharacterBody3D
## Игрок (Саман): ходьба, бег, приседание, фонарь с инерцией, действие E, удержание «тихо», сидячие и лежачие камеры.

signal strayed                   ## вышел за границу, которую держит сцена

enum Mode { FREE, LOOK, LOCKED }

const LIGHT := 16.0              ## сила фонаря
const WALK := 1.75
const RUN := 4.3
const CROUCH := 0.95
const EYE := 1.62
const EYE_CROUCH := 0.92

var _lamp := LIGHT               ## сила с поправкой на рендерер
var _dim := 1.0                  ## приглушён сценой
var _shy := 1.0                  ## приглушён, потому что светит человеку в лицо
var _blink := 1.0                ## помехи
var mode: Mode = Mode.LOCKED
var world: Node
var cam := Camera3D.new()
var rig := Node3D.new()
var light := SpotLight3D.new()
var yaw := 0.0
var pitch := 0.0
var can_run := false
var can_light := true
var light_on := false
var speed_mul := 1.0
var crouched := false
var mount: Node3D                   ## к чему привязана камера (сиденье, палатка)
var mount_offset := Vector3.ZERO
var look_center := 0.0              ## ограничение обзора сидя: центр и полуразмах
var look_range := PI
var pitch_min := -1.35
var pitch_max := 1.35
var shake := 0.0
var trauma := 0.0
var cine := false                   ## камерой управляет сцена, rig не трогаем
var breath_amp := 1.0
var bot: PlayerBot                  ## автопрохождение
var npcs: Array = []                ## от них игрок мягко отталкивается

var _shape := CollisionShape3D.new()
var _eye := EYE
var _prev := Vector3.ZERO
var _cur := Vector3.ZERO
var _bob := 0.0
var _bob_w := 0.0
var _step := 0.0
var _focus: Interactable
var _hold := 0.0
var _hold_used := false
var _far_t := 0.0
var _turn: Tween                    ## взгляд ведёт режиссура
var _roll := 0.0
var _view: ViewHand
var _tuck := 0.0                 ## рука отведена, чтобы оружие не вошло в стену
var _back := false
var _yaw_keep := 0.0


func _ready() -> void:
	process_priority = 20           # после машин и режиссуры, чтобы камера не отставала
	collision_layer = 2
	collision_mask = 1
	floor_max_angle = deg_to_rad(50)
	floor_snap_length = 0.5
	var c := CapsuleShape3D.new()
	c.radius = 0.3
	c.height = 1.75
	_shape.shape = c
	_shape.position.y = 0.875
	add_child(_shape)
	rig.top_level = true
	add_child(rig)
	cam.fov = 72.0
	cam.near = 0.05
	cam.far = 260.0
	rig.add_child(cam)
	light.light_color = Color(1.0, 0.95, 0.85)
	light.spot_range = 30.0
	light.spot_angle = 31.0
	light.spot_attenuation = 0.85
	_lamp = Settings.shaped(light, Mats.tex("res://assets/decals/flash_cookie.png"), LIGHT, 0.2)
	light.shadow_enabled = true
	light.shadow_bias = 0.04
	light.shadow_normal_bias = 1.2
	light.shadow_blur = 1.2
	light.light_volumetric_fog_energy = 1.1
	light.light_cull_mask = 0xFFFFF & ~ViewHand.LAYER
	light.light_specular = 0.7
	light.top_level = true
	light.visible = false
	add_child(light)
	_cur = global_position
	_prev = _cur


func heading() -> Vector3:
	return Vector3(-sin(yaw), 0, -cos(yaw))


func flat_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


func teleport(p: Vector3, look_yaw := 0.0) -> void:
	global_position = p
	_prev = p
	_cur = p
	velocity = Vector3.ZERO
	yaw = look_yaw
	pitch = 0.0
	_update_rig(0.0)
	reset_light()


## Плавно перевести взгляд (для режиссуры), t — время.
func glance(p: Vector3, t := 1.0) -> void:
	var v := p - eye()
	var ty := atan2(-v.x, -v.z) - (mount.global_rotation.y if mount else 0.0)
	var tp := atan2(v.y, Vector2(v.x, v.z).length())
	var a := yaw
	var b := pitch
	if _turn:
		_turn.kill()
	_turn = create_tween()
	_turn.tween_method(func(k: float) -> void:
		yaw = lerp_angle(a, ty, k)
		pitch = lerpf(b, tp, k), 0.0, 1.0, t).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)


func eye() -> Vector3:
	return rig.global_position


func set_mode(m: Mode) -> void:
	mode = m
	velocity = Vector3.ZERO
	Hud.crosshair(m == Mode.FREE)
	if m != Mode.FREE:
		_set_focus(null)


## Сесть/лечь: камера следует за узлом n. center/range — допустимый поворот относительно узла.
func mount_to(n: Node3D, offset: Vector3, center := 0.0, spread := 2.2, pmin := -1.0, pmax := 1.0) -> void:
	mount = n
	mount_offset = offset
	look_center = center
	look_range = spread
	pitch_min = pmin
	pitch_max = pmax
	yaw = center
	pitch = 0.0
	_shape.disabled = true
	set_mode(Mode.LOOK)


func unmount(p: Vector3, look_yaw := 0.0) -> void:
	mount = null
	look_range = PI
	pitch_min = -1.35
	pitch_max = 1.35
	_shape.disabled = false
	teleport(p, look_yaw)
	set_mode(Mode.FREE)


func held(action: String) -> bool:
	if bot and bot.active:
		return bot.held(action)
	return Input.is_action_pressed(action)


func torch(on: bool, silent := false) -> void:
	if light_on == on:
		return
	light_on = on
	light.visible = on
	if not silent:
		Sfx.play("flashlight", -6.0, 0.05)


func _input(e: InputEvent) -> void:
	if mode == Mode.LOCKED or get_tree().paused or (bot and bot.active):
		return
	if e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_look(e.relative * 0.0021 * Settings.sensitivity)
	elif e.is_action_pressed("flashlight") and can_light and mount == null:
		torch(not light_on)


func _look(d: Vector2) -> void:
	yaw -= d.x
	pitch = clampf(pitch - d.y * (-1.0 if Settings.invert_y else 1.0), pitch_min, pitch_max)
	if look_range < PI:
		yaw = look_center + clampf(wrapf(yaw - look_center, -PI, PI), -look_range, look_range)


func _physics_process(dt: float) -> void:
	_prev = _cur
	if mount != null or mode != Mode.FREE:
		velocity = Vector3.ZERO
		if mount == null and not is_on_floor() and mode != Mode.LOCKED:
			velocity.y = -4.0
			move_and_slide()
		_cur = global_position
		return
	var iv := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var want_run := Input.is_action_pressed("run")
	var want_crouch := Input.is_action_pressed("crouch")
	if bot and bot.active:
		iv = bot.move()
		want_run = bot.run
		want_crouch = bot.held("crouch")
	if want_crouch != crouched:
		crouched = want_crouch
		var c: CapsuleShape3D = _shape.shape
		c.height = 1.1 if crouched else 1.75
		_shape.position.y = c.height / 2.0
		Sfx.play("cloth", -20.0, 0.1)
	var sp := WALK
	if crouched:
		sp = CROUCH
	elif want_run and can_run and iv.y < 0.2:
		sp = RUN
	sp *= speed_mul
	var f := heading()
	var r := Vector3(-f.z, 0, f.x)
	var v := (r * iv.x - f * iv.y).limit_length(1.0) * sp
	velocity.x = move_toward(velocity.x, v.x, dt * 14.0)
	velocity.z = move_toward(velocity.z, v.z, dt * 14.0)
	velocity.y = -0.5 if is_on_floor() else velocity.y - 14.0 * dt
	_soft_push(dt)
	_bounds(dt)
	move_and_slide()
	if world and world.has_method("height") and global_position.y < world.height(global_position.x, global_position.z) - 1.5:
		global_position.y = world.height(global_position.x, global_position.z) + 0.2
	_cur = global_position
	_footsteps(dt)


func _soft_push(dt: float) -> void:
	for n: Node3D in npcs:
		if not is_instance_valid(n) or not n.visible or not n.is_inside_tree():
			continue
		var d := global_position - n.global_position
		d.y = 0.0
		var l := d.length()
		if l < 0.62 and l > 0.01:
			# уступает в основном спутник, игрока лишь слегка подвигает: стоящего человека не должно «нести»
			var dir := d / l
			var need := 0.62 - l
			if n is Npc and (n as Npc).pose != "sit" and (n as Npc).pose != "fixed":
				n.global_position -= dir * minf(need, 2.4 * dt)
			var along := velocity.dot(dir)
			var push := minf(need * 5.0, 0.7)
			if along < push:
				velocity += dir * minf(push - along, 14.0 * dt)


## Мягкая граница карты: чем дальше за пределы, тем сильнее разворачивает.
func _bounds(dt: float) -> void:
	if not world is ForestWorld:
		return
	var p := Vector2(global_position.x, global_position.z)
	var f: Array = (world as ForestWorld).fence(p)
	var over: float = f[0]
	_far_t = maxf(0.0, _far_t - dt)
	if over <= 0.0:
		return
	var inward: Vector2 = (f[1] - p).normalized()
	var o := Vector2(velocity.x, velocity.z)
	var out_v := -o.dot(inward)
	if out_v > 0.0:
		o += inward * out_v * clampf(over / 1.5, 0.0, 1.0)
	velocity.x = o.x
	velocity.z = o.y
	if over > 0.8 and _far_t <= 0.0:
		_far_t = 9.0
		Hud.hint("h_far", 2.5)
		strayed.emit()


func _surface() -> String:
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, 0.4, 0), global_position + Vector3(0, -0.6, 0), 1)
	var h := get_world_3d().direct_space_state.intersect_ray(q)
	return h.collider.get_meta("surface", "dirt") if not h.is_empty() and h.collider else "dirt"


func _footsteps(dt: float) -> void:
	var s := flat_speed()
	_bob_w = move_toward(_bob_w, clampf(s / WALK, 0.0, 1.5) if is_on_floor() else 0.0, dt * 5.0)
	if s < 0.2:
		return
	_step += s * dt
	_bob += s * dt
	var stride := 0.72 if s < 2.6 else 1.25
	if _step > stride:
		_step = 0.0
		var wood := _surface() == "wood"
		Sfx.play("step_wood" if wood else "step_dirt", (-22.0 if crouched else -13.0 if s < 2.6 else -8.0) + (2.0 if wood else 0.0), 0.09)
		if wood and randf() < 0.12:
			Sfx.play("floor_creak", -18.0, 0.2)


func _process(dt: float) -> void:
	if mount is Car and mode != Mode.LOCKED:
		var b := held("look_back")
		if b != _back:
			_back = b
			if b:
				_yaw_keep = yaw
			create_tween().tween_property(self, "yaw", -2.6 if b else _yaw_keep, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if bot and bot.active:
		bot.tick(self, dt)
	_update_rig(dt)
	_update_light(dt)
	if mode == Mode.FREE:
		_interact(dt)


func _update_rig(dt: float) -> void:
	if cine:
		return
	_eye = lerpf(_eye, EYE_CROUCH if crouched else EYE, 1.0 - exp(-dt * 9.0))
	var t := Time.get_ticks_msec() * 0.001
	trauma = maxf(0.0, trauma - dt * 0.9)
	var sh := shake + trauma * trauma
	var bob := Vector3.ZERO
	if Settings.head_bob:
		bob = Vector3(cos(_bob * 4.36) * 0.018, absf(sin(_bob * 4.36)) * 0.032 - 0.016, 0) * _bob_w
	bob.y += sin(t * 1.35) * 0.006 * breath_amp
	var basis_yaw := yaw
	var pos: Vector3
	if mount != null and is_instance_valid(mount):
		var o := mount_offset
		if mount is Car:
			# оборачиваясь, водитель наклоняется к проходу между сиденьями
			var a := wrapf(yaw, -PI, PI)
			o += Vector3(0.33 if a < 0.0 else -0.1, 0.05, -0.12) * smoothstep(1.3, 2.3, absf(a))
		pos = mount.global_transform * o
		basis_yaw += mount.global_rotation.y
		global_position = pos - Vector3(0, 1.0, 0)
		_cur = global_position
		_prev = _cur
	else:
		pos = _prev.lerp(_cur, Engine.get_physics_interpolation_fraction()) + Vector3(0, _eye, 0)
	var side := velocity.dot(Vector3(cos(yaw), 0, -sin(yaw)))
	_roll = lerpf(_roll, -side * 0.006, 1.0 - exp(-dt * 6.0))
	rig.global_transform = Transform3D(Basis.from_euler(Vector3(pitch, basis_yaw, _roll)), pos)
	cam.position = bob + Vector3(sin(t * 37.0), sin(t * 43.0 + 1.0), 0) * 0.02 * sh
	cam.rotation = Vector3(sin(t * 31.0) * 0.012 * sh, sin(t * 29.0 + 2.0) * 0.012 * sh, sin(t * 23.0) * 0.02 * sh)
	if _view:
		var ray := PhysicsRayQueryParameters3D.create(pos, pos - rig.global_basis.z * 0.85, 1)
		var hit := get_world_3d().direct_space_state.intersect_ray(ray)
		var near := 1.0 - pos.distance_to(hit.position) / 0.85 if hit else 0.0
		_tuck = lerpf(_tuck, near, 1.0 - exp(-dt * 10.0))
		_view.position = Vector3(0.06, -0.3, 0.22) * _tuck + Vector3(cos(_bob * 4.36) * 0.012, absf(sin(_bob * 4.36)) * -0.014, 0) * _bob_w
		_view.glow.visible = light_on


func reset_light() -> void:
	light.global_transform = rig.global_transform


func _update_light(dt: float) -> void:
	if not light_on:
		return
	var want := rig.global_transform
	want.origin += want.basis * Vector3(0.2, -0.17, -0.12)
	var q := light.global_basis.get_rotation_quaternion().slerp(want.basis.get_rotation_quaternion(), 1.0 - exp(-dt * 11.0))
	light.global_transform = Transform3D(Basis(q), want.origin)
	# вплотную к человеку луч слабеет: глаза привыкают, лицо не превращается в белое пятно
	var near := 1.0
	for n: Node3D in npcs:
		var v := n.global_position + Vector3(0, 1.3, 0) - want.origin
		var beam := smoothstep(0.75, 0.95, Vector2(v.x, v.z).normalized().dot(Vector2(-want.basis.z.x, -want.basis.z.z).normalized()))
		near = minf(near, lerpf(1.0, 0.3, beam * (1.0 - smoothstep(0.7, 4.0, v.length()))))
	_shy = lerpf(_shy, near, 1.0 - exp(-dt * 5.0))
	light.light_energy = _lamp * _dim * _shy * _blink


## Моргание фонаря (помехи рядом с «ними»).
func flicker(n := 6) -> void:
	var tw := create_tween()
	for i in n:
		tw.tween_property(self, "_blink", randf_range(0.01, 0.08), randf_range(0.03, 0.09))
		tw.tween_property(self, "_blink", 1.0, randf_range(0.03, 0.14))


# --- действие ---

func _set_focus(i: Interactable) -> void:
	if i == _focus:
		return
	_focus = i
	_hold = 0.0
	if i == null:
		Hud.prompt("")


func _interact(dt: float) -> void:
	var best: Interactable = null
	var bs := 0.0
	var f := -rig.global_basis.z
	for i: Interactable in get_tree().get_nodes_in_group("interact"):
		if not i.enabled or not i.is_visible_in_tree():
			continue
		var v := i.global_position - rig.global_position
		var d := v.length()
		if d > i.reach:
			continue
		var s := f.dot(v / maxf(d, 0.01)) - d * 0.04
		if s > i.cone and s > bs and not (i.walls and _behind_wall(i.global_position)):
			bs = s
			best = i
	_set_focus(best)
	var down := held("interact")
	if best == null:
		_hold_used = down
		return
	if best.hold <= 0.0:
		Hud.prompt("[E]  " + Loc.t(best.prompt))
		if down and not _hold_used:
			_hold_used = true
			best.use()
	else:
		if down and not _hold_used:
			if _hold == 0.0:
				best.began.emit()
			_hold += dt
			if _hold >= best.hold:
				_hold = 0.0
				_hold_used = true
				best.use()
		else:
			_hold = maxf(0.0, _hold - dt * 2.0)
		Hud.prompt("[E]  " + Loc.t(best.prompt), _hold / best.hold)
	if not down:
		_hold_used = false


## Стена между глазами и целью. Стол или полка, на которой цель лежит, не считаются.
func _behind_wall(p: Vector3) -> bool:
	var h := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(rig.global_position, p, 1))
	return not h.is_empty() and (h.position as Vector3).distance_to(p) > 0.55


func holding() -> float:
	return _hold / _focus.hold if _focus and _focus.hold > 0.0 else 0.0


func take_weapon(kind: String) -> void:
	if _view:
		_view.queue_free()
		_view = null
	if kind != "":
		_view = ViewHand.new(kind)
		rig.add_child(_view)


## Сила фонаря в долях от обычной.
func lamp(k := 1.0) -> void:
	_dim = k
