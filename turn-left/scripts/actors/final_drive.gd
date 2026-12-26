class_name FinalDrive
extends Driver
## Финальная поездка: дыхание сзади, нападение, борьба за руль, авария. Исход один, но машина слушается игрока до конца.

signal crashed

var sabina: Npc
var attackers: Array = []           ## два мутанта на заднем сиденье
var fight := 0.0                    ## 0 — спокойно, 1 — руль рвут из рук
var head_prop: Node3D
var _f := 0.0
var _crash := -1.0
var _tree: Node3D


## Спрятать двоих за спинками сидений.
func load_back_seat(list: Array) -> void:
	attackers = list
	for i in list.size():
		var m: Mutant = list[i]
		car.seat(m, "rear_l" if i == 0 else "rear_r", "sit")
		m.pose = "fixed"
		m.voice = false
		m.hunting = false
		m.position.y = -0.8
		m.visible = false


func rise(i: int, time := 0.5) -> void:
	var m: Mutant = attackers[i]
	m.visible = true
	var tw := create_tween()
	tw.tween_property(m, "position:y", 0.06, time).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Второй хватает Сабину: кисти держатся за её голову.
func grab() -> void:
	var m: Mutant = attackers[1]
	create_tween().tween_property(m, "position", m.position + Vector3(-0.04, 0.08, -0.2), 0.35)
	for i in 2:
		var h := Node3D.new()
		sabina.head.add_child(h)
		h.position = Vector3(0, 0, 0.09 if i == 0 else -0.09)
		m.rig.hands[i] = h
	m.rig.grip = 1.0
	create_tween().tween_property(m.rig, "hands_w", 1.0, 0.25)
	sabina.rig.target = null


func tear_head() -> void:
	var at := sabina.head.global_position
	sabina.rig.hide_head = true
	head_prop = (load("res://assets/characters/sabina/sabina_head.gltf") as PackedScene).instantiate()
	car.add_child(head_prop)
	head_prop.global_position = at - Vector3(0, 0.14, 0)
	head_prop.rotation.y = PI
	head_prop.scale = Vector3.ONE * Car.SIT_SCALE
	for m: MeshInstance3D in head_prop.find_children("*", "MeshInstance3D", true, false):
		m.layers = 2 | 4
	var mt: Mutant = attackers[1]
	for i in 2:
		var h: Node3D = mt.rig.hands[i]
		h.get_parent().remove_child(h)
		head_prop.add_child(h)
		h.position = Vector3(0.09 if i == 0 else -0.09, 0.14, 0)
	var tw := create_tween().set_parallel()
	tw.tween_property(head_prop, "position", head_prop.position + Vector3(-0.14, 0.13, 0.34), 0.55).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(head_prop, "rotation", Vector3(0.35, PI - 0.9, 0.3), 0.55)
	_blood(sabina.head.get_parent() as Node3D)


func _blood(host: Node3D) -> void:
	var p := CPUParticles3D.new()
	p.amount = 220
	p.lifetime = 0.6
	p.explosiveness = 0.3
	p.scale_amount_min = 0.4
	p.scale_amount_max = 1.3
	p.direction = Vector3(0, 1, 0)
	p.spread = 34.0
	p.initial_velocity_min = 0.9
	p.initial_velocity_max = 2.4
	p.gravity = Vector3(0, -7.0, 0)
	p.local_coords = true
	var s := SphereMesh.new()
	s.radius = 0.0035
	s.height = 0.014
	s.radial_segments = 6
	s.rings = 3
	s.material = Mats.flat(Color(0.2, 0.004, 0.004), 0.15)
	p.mesh = s
	car.add_child(p)
	p.global_position = host.global_position - Vector3(0, 0.05, 0)


## Последний занос: дерево появляется там, куда уже летит машина.
func crash() -> void:
	input_on = false
	_crash = 0.0
	Sfx.play("skid_long", -1.0)
	_tree = MeshInstance3D.new()
	(_tree as MeshInstance3D).mesh = Flora.dressed("pine_a", 0, -1.0, 300.0)
	road.add_child(_tree)
	var f := -car.global_basis.z
	var r := car.global_basis.x
	var at := car.global_position + f * 15.5 + r * 4.6
	at.y = road.height(at.x, at.z) - 0.1
	_tree.global_position = at
	_tree.scale = Vector3(1.5, 1.1, 1.5)


func _process(dt: float) -> void:
	_f += dt
	if fight > 0.0 and _crash < 0.0:
		swerve = (sin(_f * 3.1) * 2.1 + sin(_f * 5.7 + 1.0) * 1.3) * fight
		player.trauma = maxf(player.trauma, 0.3 * fight)
	if _crash < 0.0:
		super(dt)
		return
	# полёт с дороги
	_crash += dt
	var to := _tree.global_position - car.global_position
	to.y = 0.0
	var d := to.length()
	var want := atan2(-to.x, -to.z)
	car.rotation.y = lerp_angle(car.rotation.y, want, 1.0 - exp(-dt * 7.0))
	car.rotation.z = lerpf(car.rotation.z, 0.12, dt * 3.0)
	car.steer = 1.0
	speed = maxf(speed, 13.5)
	var f := -Vector3(sin(car.rotation.y), 0, cos(car.rotation.y))
	car.position += f * speed * dt
	car.position.y = lerpf(car.position.y, road.height(car.position.x, car.position.z) + 0.05 + absf(sin(_f * 17.0)) * 0.08, 1.0 - exp(-dt * 12.0))
	player.trauma = maxf(player.trauma, 0.75)
	if d < 3.1:
		active = false
		set_process(false)
		crashed.emit()
