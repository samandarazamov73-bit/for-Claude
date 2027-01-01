class_name AerialCamera
extends Camera3D
## Free aerial camera. Drag rotate, wheel/pinch zoom, WASD + Q/E, Shift, R reset, 1-4 altitude modes.

## Recovered from the reference photograph by matching nine landmarks (tools/pipeline/solve_camera.py).
const HERO_POS := Vector3(166, 868, 1243)
const HERO_YAW := 10.9
const HERO_PITCH := -25.9
const HERO_FOV := 49.0
const MODES: Array[String] = ["Reference aerial", "City exploration", "Building inspection", "Street level"]
var world: World; var mode := 0
var goal := HERO_POS; var vel := Vector3.ZERO
var yaw := deg_to_rad(-HERO_YAW); var pitch := deg_to_rad(HERO_PITCH); var g_yaw := yaw; var g_pitch := pitch; var g_fov := HERO_FOV
var _drag := false; var frozen := false

func setup(w: World) -> void:
	world = w; near = 0.3; far = 42000.0; fov = HERO_FOV; position = goal; rotation = Vector3(pitch, yaw, 0); make_current()

func reset() -> void:
	mode = 0; goal = HERO_POS; g_yaw = deg_to_rad(-HERO_YAW); g_pitch = deg_to_rad(HERO_PITCH); g_fov = HERO_FOV; vel = Vector3.ZERO

func jump(p: Vector3, y: float, x: float, f := HERO_FOV) -> void:
	goal = p; position = p; yaw = deg_to_rad(y); pitch = deg_to_rad(x); g_yaw = yaw; g_pitch = pitch; g_fov = f; fov = f; vel = Vector3.ZERO; rotation = Vector3(pitch, yaw, 0)

func set_mode(m: int) -> void:
	if m == 0: reset(); return
	mode = m; var f := world.focus; var dir := Vector3(-sin(g_yaw), 0, -cos(g_yaw)); g_fov = [49.0, 52.0, 55.0, 66.0][m]
	match m:
		1: goal = f - dir * 480.0 + Vector3(0, 360, 0); g_pitch = deg_to_rad(-34)
		2: goal = f - dir * 110.0; goal.y = maxf(70.0, world.data.height_around(goal.x, goal.z, 5) + 14.0); g_pitch = deg_to_rad(-22)
		3: goal = _nearest_sidewalk(f) + Vector3(0, 1.7, 0); g_pitch = deg_to_rad(2)

func _nearest_sidewalk(p: Vector3) -> Vector3:
	var best := 1.0e9; var r := Vector3(p.x, 2.75, p.z); var net := world.net
	for e in net.ped_edges:
		if e[2] == 1: continue
		var q: Vector2 = (net.ped_nodes[e[0]] + net.ped_nodes[e[1]]) * 0.5; var d := q.distance_squared_to(Vector2(p.x, p.z))
		if d < best and world.data.height_around(q.x, q.y, 1.5) < 4.0: best = d; r = Vector3(q.x, 2.75, q.y); g_yaw = atan2(net.ped_nodes[e[0]].x - net.ped_nodes[e[1]].x, net.ped_nodes[e[0]].y - net.ped_nodes[e[1]].y)
	return r

func _unhandled_input(ev: InputEvent) -> void:
	if frozen: return
	if ev is InputEventMouseButton:
		if ev.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]: _drag = ev.pressed
		elif ev.pressed and ev.button_index == MOUSE_BUTTON_WHEEL_UP: _zoom(1.0)
		elif ev.pressed and ev.button_index == MOUSE_BUTTON_WHEEL_DOWN: _zoom(-1.0)
	elif ev is InputEventMouseMotion and _drag:
		g_yaw -= ev.relative.x * 0.0032; g_pitch = clampf(g_pitch - ev.relative.y * 0.0032, -1.54, 0.75)
	elif ev is InputEventMagnifyGesture: _zoom((ev.factor - 1.0) * 9.0)
	elif ev is InputEventPanGesture: _zoom(-ev.delta.y * 0.35)
	elif ev is InputEventKey and ev.pressed and not ev.echo:
		match ev.keycode:
			KEY_R: reset()
			KEY_1: set_mode(0)
			KEY_2: set_mode(1)
			KEY_3: set_mode(2)
			KEY_4: set_mode(3)

func _zoom(n: float) -> void:
	var f := -Basis.from_euler(Vector3(g_pitch, g_yaw, 0)).z; var h := goal.y - world.data.height(goal.x, goal.z); goal += f * n * clampf(h * 0.14, 1.2, 160.0)

func _process(dt: float) -> void:
	if frozen: return
	dt = minf(dt, 0.1); var i := Vector3.ZERO; var typing := get_viewport().gui_get_focus_owner() is LineEdit
	if not typing: i = Vector3(float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A)), float(Input.is_key_pressed(KEY_E)) - float(Input.is_key_pressed(KEY_Q)), float(Input.is_key_pressed(KEY_S)) - float(Input.is_key_pressed(KEY_W)))
	var h := maxf(1.0, goal.y - 2.6); var sp := 3.2 if mode == 3 and h < 6.0 else clampf(h * 0.55, 7.0, 420.0)
	if Input.is_key_pressed(KEY_SHIFT): sp *= 2.8
	vel = vel.lerp(Basis(Vector3.UP, g_yaw) * i.limit_length(1.0) * sp, 1.0 - exp(-dt * 5.0))
	goal = _collide(goal, goal + vel * dt); var k := 1.0 - exp(-dt * 6.0)
	position = position.lerp(goal, k); position.y = maxf(position.y, minf(goal.y, _floor(position)))
	yaw = lerp_angle(yaw, g_yaw, 1.0 - exp(-dt * 12.0)); pitch = lerpf(pitch, g_pitch, 1.0 - exp(-dt * 12.0)); rotation = Vector3(pitch, yaw, 0); fov = lerpf(fov, g_fov, k); near = clampf((position.y - 2.6) * 0.02, 0.12, 4.0)

func _floor(p: Vector3) -> float: return world.data.height_around(p.x, p.z, 1.6) + 1.6

## Low moves slide along facades; descending stops on roofs; the camera never enters a solid.
func _collide(a: Vector3, b: Vector3) -> Vector3:
	b.x = clampf(b.x, -5200, 9500); b.z = clampf(b.z, -12500, 6500); b.y = clampf(b.y, 1.5, 3200.0)
	if b.y >= _floor(b): return b
	if a.y >= _floor(Vector3(b.x, a.y, a.z)) - 0.05: return Vector3(b.x, maxf(b.y, _floor(Vector3(b.x, b.y, a.z))), a.z)
	if a.y >= _floor(Vector3(a.x, a.y, b.z)) - 0.05: return Vector3(a.x, maxf(b.y, _floor(Vector3(a.x, b.y, b.z))), b.z)
	return Vector3(a.x, maxf(b.y, _floor(a)), a.z)
