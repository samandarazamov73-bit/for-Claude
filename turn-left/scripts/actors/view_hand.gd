class_name ViewHand
extends Node3D
## Рука с оружием в кадре: тело Самана без головы, правая кисть сжимает рукоять. Живёт в координатах камеры.

const LAYER := 8                 ## свой слой: фонарь за спиной руки её не засвечивает
const PALM := Vector3(0.088, 0.036, 0.004)          ## середина кулака в осях кисти
const HOLD := {"knife": ["machete", 0.62, 0.085], "axe": ["hatchet", 1.45, 0.075]}    ## модель, размер, где хват

var glow := OmniLight3D.new()    ## отсвет фонаря на руке
var _kind := ""


func _init(n_kind: String) -> void:
	_kind = n_kind


func _ready() -> void:
	var wrist := Node3D.new()
	add_child(wrist)
	# оси кисти: x — вдоль пальцев, y — ладонь, z — к большому пальцу (туда смотрит клинок)
	var up := Vector3(-0.34, 0.9, -0.3).normalized()
	var left := up.cross(Vector3(-0.62, -0.3, -1.0)).normalized()
	wrist.transform = Transform3D(Basis(left.cross(up), left, up), Vector3(0.23, -0.235, -0.43))
	var h: Array = HOLD[_kind]
	var m := MeshInstance3D.new()
	m.mesh = Mats.prop_mesh(h[0])
	m.transform = Transform3D(Basis(Vector3(0, 1, 0), Vector3(0, 0, 1), Vector3(1, 0, 0)).scaled(Vector3.ONE * h[1]), PALM - Vector3(0, 0, h[2]))
	wrist.add_child(m)
	_own(m)
	var body: Node3D = Mats.scene("res://assets/characters/saman/saman.gltf").instantiate()
	add_child(body)
	body.transform = Transform3D(Basis(Vector3.UP, PI), Vector3(0.03, -1.68, 0.02))
	Npc.tune(body, "saman")
	for q: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
		_own(q)
	var arm := HeadRig.new()
	arm.hide_head = true
	arm.hands = [null, wrist]
	arm.hands_w = 1.0
	arm.hands_turn = true
	arm.elbow = Vector3(1.0, -0.4, -0.2)
	arm.grip = 1.35
	(body.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D).add_child(arm)
	arm.setup()
	glow.light_color = Color(1.0, 0.93, 0.8)
	glow.light_energy = 0.55
	glow.omni_range = 1.6
	glow.light_cull_mask = LAYER
	glow.position = Vector3(-0.12, 0.12, -0.1)
	add_child(glow)


func _own(m: MeshInstance3D) -> void:
	m.layers = LAYER
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
