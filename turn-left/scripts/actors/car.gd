class_name Car
extends Node3D
## Машина: универсал друзей, фургон и пикап чужаков. Двери, руль, колёса, фары, поворотники, приборы, навигатор.
## Перед машины — в −Z. Движение задаёт хозяин (дорога, путь мутантов), здесь только внешний вид и звук.

const EYE := Vector3(-0.35, 1.135, -0.01)
## точка пола под каждым сиденьем; таз получается на подушке, спина — у спинки
const SEATS := {"driver": Vector3(-0.35, 0.0, -0.12), "front": Vector3(0.37, 0.0, -0.12), "rear_l": Vector3(-0.38, 0.0, 0.62), "rear_r": Vector3(0.38, 0.0, 0.62), "rear_m": Vector3(0.0, 0.01, 0.62)}
const SIT_SCALE := 0.88              ## салон модели чуть меньше настоящего
const RECLINE := 0.21                ## наклон спинки, радиан

var kind := "wagon"
var steer := 0.0                    ## −1..1
var speed := 0.0                    ## м/с, крутит колёса
var beams: SpotLight3D
var blinker := 0                    ## −1 левый
var brake := false
var parts: Dictionary = {}
var nav: MeshInstance3D
var driving_path: Array = []
var path_speed := 7.0

signal path_done

var _model: Node3D
var _blink_t := 0.0
var _blink_on := false
var _bl_l: Array[MeshInstance3D] = []
var _bl_r: Array[MeshInstance3D] = []
var _tail: Array[MeshInstance3D] = []
var _head_glow: Array[MeshInstance3D] = []
var _tail_mat: StandardMaterial3D
var _dash: OmniLight3D
var _dome: OmniLight3D
var _brk: OmniLight3D
var _engine: Node
var _wheel_r := 0.29
var _nav_mat: StandardMaterial3D
var world: Node
var _body: StaticBody3D


func _ready() -> void:
	_model = Mats.scene("res://assets/vehicles/%s/%s.gltf" % [kind, kind]).instantiate()
	add_child(_model)
	for m: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		parts[String(m.name)] = m
		m.layers = 2 | 4
		for i in m.mesh.get_surface_count():
			var o := m.mesh.surface_get_material(i) as BaseMaterial3D
			if o and not o.has_meta("tuned"):
				o.set_meta("tuned", true)
				_tune(o)
	var dims := {"wagon": [1.72, 1.35, 4.8, 0.62, 0.66], "van": [1.95, 1.9, 5.2, 0.7, 0.72], "truck": [2.05, 1.75, 4.6, 0.72, 0.85]}[kind] as Array
	var zf: float = -dims[2] / 2.0
	beams = SpotLight3D.new()
	beams.position = Vector3(0, dims[4] + 0.42, zf - 0.06)
	beams.rotation.x = deg_to_rad(-3.6)
	beams.light_color = Color(1.0, 0.93, 0.8)
	beams.spot_range = 62.0
	beams.spot_angle = 40.0
	beams.spot_attenuation = 0.75
	Settings.shaped(beams, Mats.tex("res://assets/decals/beam_cookie.png"), 75.0, 0.3)
	beams.shadow_enabled = true
	beams.shadow_blur = 1.0
	beams.shadow_bias = 0.06
	beams.light_volumetric_fog_energy = 0.35
	beams.visible = false
	add_child(beams)
	var hm := Mats.flat(Color(1.0, 0.92, 0.78), 0.3, 0.0, 6.0)
	for s in [-1, 1]:
		_head_glow.append(_lamp(Vector3(s * dims[3], dims[4], zf - 0.015), Vector2(0.17, 0.12), hm, 0.0))
	_tail_mat = StandardMaterial3D.new()
	_tail_mat.albedo_color = Color(0.25, 0.01, 0.01)
	_tail_mat.emission_enabled = true
	_tail_mat.emission = Color(1.0, 0.03, 0.02)
	_tail_mat.emission_energy_multiplier = 1.4
	var am := Mats.flat(Color(1.0, 0.5, 0.05), 0.4, 0.0, 4.0)
	for s in [-1, 1]:
		_tail.append(_lamp(Vector3(s * (dims[3] + 0.05), dims[4] + 0.08, -zf + 0.012), Vector2(0.16, 0.12), _tail_mat, PI))
		var arr := _bl_l if s == -1 else _bl_r
		arr.append(_lamp(Vector3(s * (dims[3] + 0.13), dims[4] - 0.02, zf - 0.01), Vector2(0.09, 0.08), am, 0.0))
		arr.append(_lamp(Vector3(s * (dims[3] + 0.05), dims[4] - 0.06, -zf + 0.014), Vector2(0.14, 0.06), am, PI))
	_brk = OmniLight3D.new()
	_brk.position = Vector3(0, dims[4], -zf + 0.35)
	_brk.light_color = Color(1.0, 0.06, 0.03)
	_brk.omni_range = 5.0
	_brk.light_cull_mask = 1       # салон и люди в слоях 2 и 4 — их стоп-сигнал не красит
	_brk.light_energy = 0.35
	add_child(_brk)
	_dash = OmniLight3D.new()
	_dash.position = Vector3(-0.32, 0.82, -0.32)
	_dash.light_color = Color(0.72, 0.9, 0.74)
	_dash.omni_range = 1.5
	_dash.light_energy = 0.1
	add_child(_dash)
	_dome = OmniLight3D.new()
	_dome.position = Vector3(0, 1.12, 0.5)
	_dome.light_color = Color(1.0, 0.8, 0.55)
	_dome.omni_range = 2.4
	_dome.light_energy = 0.0
	add_child(_dome)
	if kind == "wagon":
		_build_dash()
	_body = StaticBody3D.new()
	_body.set_meta("surface", "wood")
	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = Vector3(dims[0], dims[1], dims[2])
	cs.shape = bx
	cs.position.y = dims[1] / 2.0 + 0.1
	_body.add_child(cs)
	add_child(_body)
	lights(false)
	_blinkers(false)


func solid(on: bool) -> void:
	_body.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED


func _tune(o: BaseMaterial3D) -> void:
	var n := o.resource_name
	if n.contains("GLASS"):
		o.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		o.albedo_color = Color(0.03, 0.04, 0.045, 0.13)
		o.roughness = 0.06
		o.metallic = 0.0
		o.metallic_specular = 0.55
		o.cull_mode = BaseMaterial3D.CULL_DISABLED
	elif n.contains("INTERIOR"):
		o.albedo_color = Color(2.1, 1.95, 1.8)
		o.roughness = 0.8
		o.cull_mode = BaseMaterial3D.CULL_DISABLED
	elif n == "Body":
		o.roughness = 0.34 if kind != "truck" else 0.7
		o.metallic = 0.25
		o.clearcoat_enabled = kind == "wagon"
		o.clearcoat = 0.4


func _lamp(p: Vector3, s: Vector2, m: Material, ry: float) -> MeshInstance3D:
	var q := QuadMesh.new()
	q.size = s
	q.material = m
	var i := MeshInstance3D.new()
	i.mesh = q
	i.position = p
	i.rotation.y = PI + ry
	i.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(i)
	return i


## Приборы и телефон-навигатор на держателе.
func _build_dash() -> void:
	_nav_mat = StandardMaterial3D.new()
	_nav_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_nav_mat.albedo_texture = Mats.tex("res://assets/decals/nav_straight.png")
	_nav_mat.albedo_color = Color(0.9, 0.9, 0.9)
	nav = MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(0.19, 0.115, 0.01)
	b.material = Mats.flat(Color(0.02, 0.02, 0.022), 0.4)
	nav.mesh = b
	nav.position = Vector3(0.05, 0.955, -0.42)
	nav.rotation = Vector3(-0.22, -0.32, 0)
	add_child(nav)
	var q := QuadMesh.new()
	q.size = Vector2(0.178, 0.104)
	q.material = _nav_mat
	var s := MeshInstance3D.new()
	s.mesh = q
	s.position.z = 0.0062
	s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	nav.add_child(s)
	var gl := OmniLight3D.new()
	gl.position = Vector3(0, 0, 0.12)
	gl.light_color = Color(0.6, 0.75, 0.95)
	gl.omni_range = 0.9
	gl.light_energy = 0.1
	nav.add_child(gl)


func screen(tex: String) -> void:
	if _nav_mat:
		_nav_mat.albedo_texture = Mats.tex("res://assets/decals/%s.png" % tex)


func nav_power(on: bool) -> void:
	if nav:
		nav.visible = on


func lights(on: bool) -> void:
	beams.visible = on
	_dash.visible = on
	_brk.visible = on
	for m in _head_glow:
		m.visible = on
	for m in _tail:
		m.visible = on


func dome(e: float, t := 0.4) -> void:
	create_tween().tween_property(_dome, "light_energy", e, t)


func door(n: String, deg: float, time := 0.7) -> void:
	var d: Node3D = parts.get(n)
	if d == null:
		return
	var s := -1.0 if n.ends_with("l") else 1.0
	if deg > 1.0:
		Sfx.play_at("car_door_open", d.global_position, 0.0, 5.0)
	create_tween().tween_property(d, "rotation:y", deg_to_rad(deg) * s, time).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT if deg > 1.0 else Tween.EASE_IN)
	if deg <= 1.0:
		get_tree().create_timer(time * 0.92, false).timeout.connect(func() -> void:
			if is_instance_valid(d) and d.is_inside_tree():
				Sfx.play_at("car_door_close", d.global_position, 0.0, 6.0))


func engine(on: bool, sound := "", db := -6.0) -> void:
	Sfx.stop(_engine, 0.8)
	_engine = null
	if on:
		_engine = Sfx.loop(sound if sound != "" else ("car_idle_out" if kind == "wagon" else "truck_idle"), self, db, 0.6, 9.0)


func seat(n: Npc, place: String, anim := "sit") -> void:
	if n.get_parent():
		n.get_parent().remove_child(n)
	add_child(n)
	n.ground_lock = false
	n.halt(anim)
	n.position = SEATS[place]
	n.basis = Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, -RECLINE) * Basis.from_scale(Vector3.ONE * SIT_SCALE)
	n.rig.car_legs = 1.2


func _blinkers(on: bool) -> void:
	for m in _bl_l:
		m.visible = on and blinker == -1
	for m in _bl_r:
		m.visible = on and blinker == 1


## Поехать по точкам (для чужих машин). Высоту берёт у мира.
func drive(pts: Array, v: float) -> void:
	driving_path = pts.duplicate()
	path_speed = v


func _process(dt: float) -> void:
	if not driving_path.is_empty():
		_drive(dt)
	var w := speed / _wheel_r * dt
	for n in ["wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr"]:
		var m: Node3D = parts.get(n)
		if m:
			var roll: float = m.get_meta("roll", 0.0) - w
			m.set_meta("roll", fmod(roll, TAU))
			m.basis = Basis(Vector3.UP, -steer * 0.45 if n.contains("f") and not n.contains("r") else 0.0) * Basis(Vector3.RIGHT, roll)
	var sw: Node3D = parts.get("steering")
	if sw:
		if not sw.has_meta("b"):
			sw.set_meta("b", sw.basis)
		sw.basis = Basis(Vector3(0, 0.42, 0.9).normalized(), -steer * 2.1) * (sw.get_meta("b") as Basis)
		var hub: Node3D = get_node_or_null("wheel_hub")
		if hub:
			hub.basis = Basis(Vector3(0, 0.42, 0.9).normalized(), -steer * 0.7)
	_tail_mat.emission_energy_multiplier = 4.5 if brake else 1.4
	_brk.light_energy = 1.3 if brake else 0.35
	if blinker != 0:
		_blink_t -= dt
		if _blink_t <= 0.0:
			_blink_t = 0.38
			_blink_on = not _blink_on
			_blinkers(_blink_on)
			Sfx.play("blinker_on" if _blink_on else "blinker_off", -10.0)
	elif _blink_on:
		_blink_on = false
		_blinkers(false)


func _drive(dt: float) -> void:
	var g: Vector3 = driving_path[0]
	var d := Vector2(g.x - position.x, g.z - position.z)
	if d.length() < maxf(0.8, speed * dt * 1.5):
		driving_path.pop_front()
		if driving_path.is_empty():
			speed = 0.0
			path_done.emit()
		return
	speed = move_toward(speed, path_speed, dt * 3.0)
	var want := atan2(-d.x, -d.y)
	var diff := wrapf(want - rotation.y, -PI, PI)
	steer = clampf(-diff * 2.0, -1.0, 1.0)
	rotation.y += clampf(diff, -1.4 * dt, 1.4 * dt)
	var f := -Vector3(sin(rotation.y), 0, cos(rotation.y))
	position += f * speed * dt
	if world:
		var a: float = world.height(position.x + f.x * 1.4, position.z + f.z * 1.4)
		var b: float = world.height(position.x - f.x * 1.4, position.z - f.z * 1.4)
		position.y = lerpf(position.y, (a + b) / 2.0, 1.0 - exp(-dt * 10.0))
		rotation.x = lerpf(rotation.x, atan2(a - b, 2.8), 1.0 - exp(-dt * 6.0))


## Снять руки с руля (перед сменой карты).
func hold_release(n: Npc) -> void:
	n.rig.hands_w = 0.0
	n.rig.hands = [null, null]


## Заглушить и погасить всё: сцена начинается заново.
func reset() -> void:
	lights(false)
	engine(false)
	nav_power(true)
	screen("nav_straight")
	blinker = 0
	brake = false
	steer = 0.0


## Водитель держит руль: цели для кистей крутятся вместе с баранкой.
func hold_wheel(n: Npc) -> void:
	var sw: Node3D = parts.get("steering")
	if sw == null:
		return
	var hub: Node3D = get_node_or_null("wheel_hub")
	if hub == null:
		hub = Node3D.new()
		hub.name = "wheel_hub"
		add_child(hub)
		hub.position = sw.position
		for i in 2:
			var h := Node3D.new()
			hub.add_child(h)
			h.position = Vector3(-0.128 if i == 0 else 0.128, 0.03, 0.075)
	n.rig.hands = hub.get_children()
	n.rig.hands_w = 1.0
	n.rig.grip = 1.0
