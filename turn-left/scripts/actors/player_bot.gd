class_name PlayerBot
extends RefCounted
## Автопрохождение для проверки: идёт к цели, смотрит, жмёт и держит нужные клавиши. Включается ключом --autoplay.
## Ключ --lag=N: каждый раз, когда сцена чего-то ждёт, сначала N секунд стоит, как задумавшийся игрок.

var active := true
var path: Array = []                ## точки, по которым идти
var look: Variant = null            ## Vector3 — куда смотреть
var hold: Dictionary = {}           ## действие -> держать?
var face: Node3D                    ## кто сейчас говорит
var run := false
var target: Interactable
var idle := 0.0                     ## сколько ещё стоять без дела
var _press := 0.0
var _stuck := 0.0
var _side := 0.0
var _last := Vector3.ZERO


func held(a: String) -> bool:
	if idle > 0.0:
		return false
	if a == "interact" and target != null and is_instance_valid(target) and target.enabled:
		return _press > 0.15
	return hold.get(a, false)


func goto(pts: Array, i: Interactable = null) -> void:
	path = pts.duplicate()
	target = i
	_press = 0.0


func tick(p: Player, dt: float) -> void:
	if idle > 0.0:
		idle -= dt
		return
	var at: Variant = null
	if not path.is_empty():
		at = path[0]
		if Vector2(at.x - p.global_position.x, at.z - p.global_position.z).length() < 0.6:
			path.pop_front()
	if target != null and is_instance_valid(target) and target.enabled:
		var d := target.global_position.distance_to(p.eye())
		if path.is_empty() and d > target.reach * 0.85:
			path = [target.global_position]
		if d < target.reach * 0.95:
			look = target.global_position
			_press += dt
			if d < target.reach * 0.6:
				path.clear()
	if look == null and is_instance_valid(face) and face.is_visible_in_tree():
		at = face.global_position
	else:
		at = look
	var l: Variant = at if path.is_empty() or (target != null and _press > 0.0) else Vector3(path[0].x, p.eye().y, path[0].z)
	if l != null and p.mode == Player.Mode.FREE:
		var v: Vector3 = l - p.eye()
		p.yaw = lerp_angle(p.yaw, atan2(-v.x, -v.z), minf(1.0, dt * 9.0))
		p.pitch = lerpf(p.pitch, clampf(atan2(v.y, Vector2(v.x, v.z).length()), -1.2, 1.2), minf(1.0, dt * 9.0))
	if not path.is_empty() and p.mode == Player.Mode.FREE:
		if p.global_position.distance_to(_last) < 0.25 * dt:
			_stuck += dt
		else:
			_stuck = maxf(0.0, _stuck - dt * 0.5)
		if _stuck > 0.5:
			_side = 0.9 if randf() < 0.5 else -0.9
			_stuck = -0.6
		_side = move_toward(_side, 0.0, dt * 0.9)
	_last = p.global_position


func move() -> Vector2:
	return Vector2.ZERO if path.is_empty() or idle > 0.0 else Vector2(_side, -1.0)
