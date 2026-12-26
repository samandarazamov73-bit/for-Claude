class_name House
extends Node3D
## Дом чужаков. Пять комнат по спирали: прихожая -> кухня -> жилая -> мастерская -> последняя -> чёрный ход.
## Стены собираются MeshKit из досок и штукатурки, кровь — отдельные накладки, свет — тусклые керосинки.

const FLOOR := 0.16
const H := 2.55
const HALF := Vector2(7, 5)
const TH := 0.09

var marks: Dictionary = {}          ## имя -> Node3D
var front: HouseDoor
var back: HouseDoor
var last_door: HouseDoor
var lamps: Array[OmniLight3D] = []
var heads: Node3D
var knife: Node3D
var axe: Node3D
var key: Node3D
var padlock: Node3D
var porch: OmniLight3D
var dim := 1.0                      ## общая яркость керосинок

var _kit := MeshKit.new()
var _t := 0.0
var _m: Dictionary = {}


class HouseDoor extends Node3D:
	var leaf: Node3D
	var _tw: Tween

	func swing(deg: float, time := 1.4, sound := "door_creak") -> void:
		if sound != "":
			Sfx.play_at(sound, global_position + Vector3(0, 1, 0), -2.0, 6.0)
		if _tw:
			_tw.kill()
		_tw = create_tween()
		_tw.tween_property(leaf, "rotation:y", deg_to_rad(deg), time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _ready() -> void:
	_m = {
		"out": Mats.pbr("weathered_planks", 0.5, Color(0.62, 0.6, 0.58), 0.35), "hall": Mats.pbr("raw_plank_wall", 0.5, Color(0.6, 0.55, 0.5)),
		"kitchen": Mats.pbr("damaged_plaster", 0.45, Color(0.62, 0.6, 0.52)), "living": Mats.pbr("decrepit_wallpaper", 0.5, Color(0.62, 0.58, 0.5)),
		"work": Mats.pbr("wood_planks_grey", 0.5, Color(0.5, 0.46, 0.43)), "last": Mats.pbr("damaged_plaster", 0.45, Color(0.45, 0.4, 0.35)),
		"floor": Mats.pbr("old_wood_floor", 0.5, Color(0.62, 0.56, 0.5)), "ceil": Mats.pbr("old_planks_02", 0.5, Color(0.42, 0.4, 0.38)),
		"roof": Mats.pbr("rusty_corrugated_iron", 0.5, Color(0.6, 0.58, 0.56), 0.2), "trim": Mats.pbr("weathered_planks", 0.7, Color(0.45, 0.42, 0.4), 0.2)}
	_walls()
	_kit.commit(self, 1)
	_inside()
	_kit.commit(self, 2)
	_blood()
	_kit.commit(self, 2, false)
	_doors()
	_furnish()
	_yard()


# --- коробка ---

func _wall(kit_mat: Material, a: Vector2, b: Vector2, off: float, holes: Array) -> void:
	var d := (b - a)
	var L := d.length()
	d /= L
	var n := Vector2(-d.y, d.x)
	var basis := Basis(Vector3(d.x, 0, d.y), Vector3.UP, Vector3(-d.y, 0, d.x))
	var put := func(t0: float, t1: float, y0: float, y1: float) -> void:
		if t1 - t0 < 0.02 or y1 - y0 < 0.02:
			return
		var c := a + d * (t0 + t1) / 2.0 + n * off
		_kit.box(kit_mat, Vector3(c.x, FLOOR + (y0 + y1) / 2.0, c.y), Vector3(t1 - t0, y1 - y0, TH), basis)
	var t := 0.0
	holes.sort_custom(func(p: Array, q: Array) -> bool: return p[0] < q[0])
	for h: Array in holes:
		put.call(t, h[0] - h[1] / 2.0, 0.0, H)
		put.call(h[0] - h[1] / 2.0, h[0] + h[1] / 2.0, 0.0, h[2])
		put.call(h[0] - h[1] / 2.0, h[0] + h[1] / 2.0, h[3], H)
		t = h[0] + h[1] / 2.0
	put.call(t, L, 0.0, H)


const DOOR_H := 2.05
## [ось X?, a, b, материал снаружи/слева, внутри/справа, проёмы [t, ширина, низ, верх]]
func _walls() -> void:
	var o := TH / 2.0
	var S := [[3.0, 1.0, 0.0, DOOR_H], [9.0, 0.95, 0.95, 1.85], [12.0, 0.95, 0.95, 1.85]]
	var N := [[3.0, 0.95, 0.95, 1.85], [8.0, 0.9, 0.95, 1.85]]
	var W := [[1.6, 0.95, 0.0, DOOR_H], [8.0, 0.9, 0.95, 1.85]]
	var E := [[3.0, 0.9, 0.95, 1.85], [8.0, 0.9, 0.95, 1.85]]
	# наружная обшивка: слой 1, её освещает луна
	_wall(_m.out, Vector2(-7, 5), Vector2(7, 5), o, S)
	_wall(_m.out, Vector2(7, -5), Vector2(-7, -5), o, N)
	_wall(_m.out, Vector2(-7, -5), Vector2(-7, 5), o, W)
	_wall(_m.out, Vector2(7, 5), Vector2(7, -5), o, E)
	# крыша
	var ang := atan2(1.7, 5.6)
	for s: float in [-1.0, 1.0]:
		_kit.box(_m.roof, Vector3(0, FLOOR + H + 0.86, s * 2.85), Vector3(15.2, 0.05, 6.1), Basis(Vector3.RIGHT, s * ang), false)
	for x: float in [-7.05, 7.05]:
		_kit.tri(_m.out, Vector3(x, FLOOR + H, 5), Vector3(x, FLOOR + H, -5), Vector3(x, FLOOR + H + 1.62, 0))
	# столбы, крыльцо, трубы
	for x: float in [-7.0, 7.0]:
		for z: float in [-5.0, 5.0]:
			_kit.box(_m.trim, Vector3(x, 1.3, z), Vector3(0.24, 2.9, 0.24))
	_kit.box(_m.trim, Vector3(0, 0.0, 0), Vector3(14.2, 0.24, 10.2), Basis(), true, 0b110011)
	for d: Array in [[Vector3(-4, 0.02, 5.75), 0.0], [Vector3(-7.75, 0.02, -3.4), PI / 2.0]]:
		var b := Basis(Vector3.UP, d[1])
		_kit.box(_m.trim, d[0], Vector3(1.5, 0.2, 1.3), b * Basis(Vector3.RIGHT, 0.12))
	_kit.box(_m.trim, Vector3(-4, 2.75, 5.75), Vector3(2.2, 0.06, 1.5), Basis(Vector3.RIGHT, 0.16), false)
	for x: float in [-5.0, -3.0]:
		_kit.box(_m.trim, Vector3(x, 1.35, 6.35), Vector3(0.1, 2.7, 0.1))
	# доски на окнах
	var r := RandomNumberGenerator.new()
	r.seed = 9
	for w: Array in [[Vector3(2, 0, 5.12), 0.0], [Vector3(5, 0, 5.12), 0.0], [Vector3(-7.12, 0, 3), PI / 2], [Vector3(7.12, 0, 2), PI / 2], [Vector3(7.12, 0, -3), PI / 2], [Vector3(4, 0, -5.12), 0.0], [Vector3(-1, 0, -5.12), 0.0]]:
		for k in 3:
			_kit.box(_m.trim, w[0] + Vector3(0, FLOOR + 1.08 + k * 0.32, 0), Vector3(1.25, 0.17, 0.03), Basis(Vector3.UP, w[1]) * Basis(Vector3.BACK, r.randf_range(-0.13, 0.13)), false)


func _inside() -> void:
	var o := TH / 2.0
	var S := [[3.0, 1.0, 0.0, DOOR_H]]
	_wall(_m.hall, Vector2(-7, 5), Vector2(-1, 5), -o, S.duplicate(true))
	_wall(_m.kitchen, Vector2(-1, 5), Vector2(7, 5), -o, [[3.0, 0.95, 0.95, 1.85], [6.0, 0.95, 0.95, 1.85]])
	_wall(_m.living, Vector2(7, -5), Vector2(1, -5), -o, [[3.0, 0.95, 0.95, 1.85]])
	_wall(_m.work, Vector2(1, -5), Vector2(-3, -5), -o, [[2.0, 0.9, 0.95, 1.85]])
	_wall(_m.last, Vector2(-3, -5), Vector2(-7, -5), -o, [])
	_wall(_m.last, Vector2(-7, -5), Vector2(-7, 1), -o, [[1.6, 0.95, 0.0, DOOR_H]])
	_wall(_m.hall, Vector2(-7, 1), Vector2(-7, 5), -o, [[2.0, 0.9, 0.95, 1.85]])
	_wall(_m.kitchen, Vector2(7, 5), Vector2(7, 1), -o, [[3.0, 0.9, 0.95, 1.85]])
	_wall(_m.living, Vector2(7, 1), Vector2(7, -5), -o, [[4.0, 0.9, 0.95, 1.85]])
	# перегородки: у каждой стороны свой материал
	var pair := func(a: Vector2, b: Vector2, left: Material, right: Material, holes: Array) -> void:
		_wall(left, a, b, o, holes.duplicate(true))
		_wall(right, a, b, -o, holes.duplicate(true))
	pair.call(Vector2(-1, 1), Vector2(-1, 5), _m.hall, _m.kitchen, [[1.6, 0.95, 0.0, DOOR_H]])
	pair.call(Vector2(-7, 1), Vector2(-3, 1), _m.hall, _m.last, [])
	pair.call(Vector2(-3, 1), Vector2(-1, 1), _m.hall, _m.work, [])
	pair.call(Vector2(-1, 1), Vector2(1, 1), _m.kitchen, _m.work, [])
	pair.call(Vector2(1, 1), Vector2(7, 1), _m.kitchen, _m.living, [[4.0, 0.95, 0.0, DOOR_H]])
	pair.call(Vector2(1, -5), Vector2(1, 1), _m.work, _m.living, [[1.6, 0.95, 0.0, DOOR_H]])
	pair.call(Vector2(-3, -5), Vector2(-3, 1), _m.last, _m.work, [[4.8, 0.95, 0.0, DOOR_H]])
	_kit.box(_m.floor, Vector3(0, FLOOR - 0.05, 0), Vector3(14, 0.1, 10))
	_kit.box(_m.ceil, Vector3(0, FLOOR + H + 0.03, 0), Vector3(14.1, 0.06, 10.1))
	for x: float in [-5.5, -2.0, 1.5, 5.0]:
		_kit.box(_m.trim, Vector3(x, FLOOR + H - 0.08, 0), Vector3(0.14, 0.16, 9.9), Basis(), false)


func _blood() -> void:
	var y := FLOOR + 0.006
	var up := Vector3.UP
	var F := func(mask: String, x: float, z: float, s: float, fresh: float, spin := 0.0, yy := 0.0) -> void:
		_kit.decal(Mats.blood(mask, fresh), Vector3(x, y + yy, z), Vector2(s, s), up, spin)
	var W := func(mask: String, p: Vector3, s: float, n: Vector3, fresh: float, spin := 0.0) -> void:
		_kit.decal(Mats.blood(mask, fresh), p + n * (TH + 0.004), Vector2(s, s), n, spin)
	# прихожая: старые следы и свежий след волочения внутрь
	F.call("blood_drag", -4.0, 3.9, 1.9, 0.55, 0.05)
	F.call("blood_drag", -2.9, 2.75, 1.9, 0.6, 1.35, 0.001)
	F.call("blood_splat_1", -5.6, 2.2, 1.5, 0.1, 0.4)
	W.call("blood_hand_2", Vector3(-1.0, 1.35, 3.45), 0.34, Vector3.LEFT, 0.55, 0.3)
	W.call("blood_hand_1", Vector3(-1.0, 1.6, 1.7), 0.3, Vector3.LEFT, 0.5, -0.4)
	W.call("blood_drip_1", Vector3(-5.2, 1.5, 1.0), 1.3, Vector3.BACK, 0.1)
	# кухня
	F.call("blood_drag", 0.6, 2.6, 2.1, 0.62, PI / 2, 0.001)
	F.call("blood_drag", 2.6, 2.5, 2.1, 0.62, PI / 2 + 0.06, 0.002)
	F.call("blood_drag", 4.4, 1.9, 1.7, 0.65, 0.5, 0.003)
	F.call("blood_pool_1", 3.0, 3.6, 2.2, 0.75)
	F.call("blood_splat_2", 1.0, 4.0, 1.8, 0.3, 1.0)
	W.call("blood_splat_3", Vector3(3.0, 1.35, 1.0), 1.9, Vector3.BACK, 0.7)
	W.call("blood_drip_2", Vector3(1.6, 1.5, 1.0), 1.5, Vector3.BACK, 0.35)
	W.call("blood_splat_1", Vector3(7.0, 1.4, 3.9), 1.4, Vector3.LEFT, 0.2, 0.8)
	W.call("blood_hand_2", Vector3(4.32, 1.2, 1.0), 0.32, Vector3.BACK, 0.7, 0.5)
	# жилая
	F.call("blood_drag", 4.6, 0.0, 2.0, 0.66, 0.12)
	F.call("blood_drag", 3.6, -1.9, 2.1, 0.66, 0.65, 0.001)
	F.call("blood_drag", 2.0, -3.1, 1.9, 0.68, 1.35, 0.002)
	F.call("blood_pool_2", 5.6, -3.7, 1.7, 0.15)
	W.call("blood_drip_1", Vector3(5.4, 1.45, -5.0), 1.5, Vector3.BACK, 0.15)
	W.call("blood_hand_1", Vector3(1.0, 1.3, -2.55), 0.32, Vector3.RIGHT, 0.7, 0.2)
	# мастерская
	F.call("blood_drag", 0.2, -3.3, 1.8, 0.7, PI / 2, 0.001)
	F.call("blood_drag", -1.3, -2.2, 2.0, 0.7, 0.75, 0.002)
	F.call("blood_drag", -2.4, -0.7, 1.8, 0.72, 0.9, 0.003)
	F.call("blood_splat_2", -0.4, -0.6, 1.7, 0.4)
	W.call("blood_splat_1", Vector3(-1.4, 1.3, 1.0), 1.7, Vector3.FORWARD, 0.5)
	# последняя
	F.call("blood_pool_1", -5.0, -3.9, 2.8, 0.95)
	F.call("blood_pool_2", -4.6, -2.0, 2.2, 0.85, 0.7, 0.001)
	F.call("blood_drag", -3.9, -0.9, 1.9, 0.8, 1.0, 0.002)
	F.call("blood_splat_1", -6.0, -1.6, 2.2, 0.6, 2.0, 0.003)
	W.call("blood_splat_3", Vector3(-5.6, 1.45, -5.0), 2.2, Vector3.BACK, 0.9)
	W.call("blood_drip_1", Vector3(-4.3, 1.35, -5.0), 1.9, Vector3.BACK, 0.9)
	W.call("blood_drip_2", Vector3(-7.0, 1.4, -1.6), 1.7, Vector3.RIGHT, 0.5)
	W.call("blood_splat_2", Vector3(-3.0, 1.4, -3.2), 1.9, Vector3.LEFT, 0.8, 0.5)
	W.call("blood_hand_2", Vector3(-3.0, 1.1, -1.25), 0.34, Vector3.LEFT, 0.9, -0.3)


func _door(hinge: Vector3, yaw: float, w := 0.92) -> HouseDoor:
	var d := HouseDoor.new()
	d.position = hinge
	d.rotation.y = yaw
	add_child(d)
	d.leaf = Node3D.new()
	d.add_child(d.leaf)
	var k := MeshKit.new()
	for i in 4:
		k.box(_m.out, Vector3(w * (i + 0.5) / 4.0, DOOR_H / 2.0, 0), Vector3(w / 4.0 - 0.008, DOOR_H - 0.03, 0.035), Basis(), false)
	k.box(_m.trim, Vector3(w / 2, 0.45, 0.03), Vector3(w * 0.94, 0.13, 0.03), Basis(), false)
	k.box(_m.trim, Vector3(w / 2, 1.6, 0.03), Vector3(w * 0.94, 0.13, 0.03), Basis(), false)
	k.box(Mats.flat(Color(0.14, 0.12, 0.1), 0.4, 0.9), Vector3(w * 0.9, 1.02, 0.05), Vector3(0.03, 0.14, 0.05), Basis(), false)
	k.shapes.append([Transform3D(Basis(), Vector3(w / 2, DOOR_H / 2, 0)), Vector3(w, DOOR_H, 0.06)])
	k.commit(d.leaf, 1 | 2)
	return d


func _doors() -> void:
	front = _door(Vector3(-4.46, FLOOR, 5.0), 0.0)
	back = _door(Vector3(-7.0, FLOOR, -2.94), PI / 2.0)
	last_door = _door(Vector3(-3.0, FLOOR, 0.26), PI / 2.0)
	mark("front", Vector3(-4.0, 1.2, 5.05))
	mark("back", Vector3(-6.95, 1.2, -3.4))
	mark("last_door", Vector3(-3.0, 1.2, -0.2))


func mark(n: String, p: Vector3) -> Node3D:
	var m := Node3D.new()
	m.name = "mark_" + n
	m.position = p
	add_child(m)
	marks[n] = m
	return m


func pos(n: String) -> Vector3:
	return (marks[n] as Node3D).global_position


func prop(n: String, p: Vector3, yaw := 0.0, s := 1.0, solid := Vector3.ZERO, rot := Vector3.ZERO) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = Mats.prop_mesh(n)
	m.layers = 2
	m.position = p + Vector3(0, FLOOR, 0)
	m.rotation = Vector3(rot.x, yaw, rot.z)
	m.scale = Vector3(s, s, s)
	add_child(m)
	if solid != Vector3.ZERO:
		var b := StaticBody3D.new()
		b.set_meta("surface", "wood")
		var cs := CollisionShape3D.new()
		var bx := BoxShape3D.new()
		bx.size = solid
		cs.shape = bx
		cs.position.y = solid.y / 2.0
		b.add_child(cs)
		m.add_child(b)
	return m


func _lamp(p: Vector3, e: float, r: float, c := Color(1.0, 0.76, 0.5)) -> OmniLight3D:
	prop("vintage_oil_lamp", p, randf() * 6.0, 0.5)
	var l := OmniLight3D.new()
	l.position = p + Vector3(0, FLOOR + 0.22, 0)
	l.light_color = c
	l.light_energy = e
	l.omni_range = r
	l.omni_attenuation = 1.3
	l.shadow_enabled = false
	l.set_meta("e", e)
	l.distance_fade_enabled = true
	l.distance_fade_begin = 24.0
	add_child(l)
	lamps.append(l)
	var g := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.022
	s.height = 0.05
	s.radial_segments = 8
	s.rings = 4
	s.material = Mats.flat(Color(1.0, 0.65, 0.25), 0.5, 0.0, 5.0)
	g.mesh = s
	g.position = p + Vector3(0, FLOOR + 0.16, 0)
	g.layers = 2
	add_child(g)
	return l


func _furnish() -> void:
	# прихожая: чужие вещи
	var r := RandomNumberGenerator.new()
	r.seed = 77
	for q: Array in [[Vector3(-6.3, 0, 1.45), 0.0, 1.0], [Vector3(-6.2, 0, 1.75), 0.12, 0.85], [Vector3(-6.25, 0.5, 1.5), -0.1, 0.8], [Vector3(-4.7, 0, 1.4), 0.3, 0.75]]:
		prop("vintage_suitcase", q[0], q[1], q[2])
	for i in 5:
		prop("rubber_boots", Vector3(-6.4 + (i % 3) * 0.9 + r.randf() * 0.1, 0, 2.3 + (i / 3) * 0.4), r.randf_range(-0.5, 0.5), r.randf_range(0.7, 0.8))
	_shoes(r)
	prop("trashbag", Vector3(-1.6, 0, 4.4), 0.4, 1.2)
	prop("trashbag", Vector3(-2.2, 0, 4.55), 1.9, 1.0)
	prop("cardboard_box_01", Vector3(-6.6, 0, 4.4), 0.3, 1.3)
	mark("shoes", Vector3(-5.5, 0.7, 2.3))
	_lamp(Vector3(-1.55, 0, 3.9), 1.0, 5.0)
	# кухня
	prop("wooden_table_02", Vector3(3.0, 0, 3.4), 0.05, 1.25, Vector3(1.14, 0.8, 0.7))
	prop("painted_wooden_chair_01", Vector3(1.9, 0, 3.9), 0.9, 1.0)
	prop("painted_wooden_chair_01", Vector3(3.7, 0, 4.45), 2.9, 1.0, Vector3.ZERO, Vector3(0, 0, 0))
	prop("WoodenChair_01", Vector3(4.6, 0, 3.3), -1.7, 0.45)
	prop("barrel_stove", Vector3(6.4, 0, 1.6), -0.8, 1.1, Vector3(0.6, 0.9, 0.6))
	prop("worn_metal_rack", Vector3(-0.55, 0, 4.4), PI / 2, 1.0, Vector3(0.9, 1.9, 0.6))
	prop("wooden_bucket_01", Vector3(2.0, 0, 2.9), 0.3, 0.8)
	prop("Barrel_01", Vector3(6.5, 0, 4.4), 0.0, 1.0, Vector3(0.6, 0.9, 0.6))
	prop("handsaw_wood", Vector3(3.2, 1.01, 3.35), 1.2, 1.0, Vector3.ZERO, Vector3(0, 0, PI / 2))
	_lamp(Vector3(2.55, 1.0, 3.2), 1.7, 6.5)
	_meat()
	mark("table", Vector3(3.0, 1.2, 3.4))
	# жилая
	prop("old_bed_frame", Vector3(6.3, 0, -3.6), 0.0, 1.0, Vector3(0.9, 0.7, 2.0))
	prop("Television_01", Vector3(2.0, 0.86, 0.55), PI, 1.0)
	prop("drawer_cabinet", Vector3(4.2, 0, -4.68), 0.0, 1.0, Vector3(1.1, 1.85, 0.5))
	prop("wooden_crate_01", Vector3(2.0, 0, 0.55), 0.0, 1.0, Vector3(0.8, 0.8, 0.4)).scale = Vector3(1, 2.4, 1.2)
	prop("wooden_bookshelf_worn", Vector3(6.62, 0, -0.7), -PI / 2, 1.0, Vector3(1.4, 2.0, 0.55))
	prop("Ukulele_01", Vector3(5.6, 0.0, 0.7), 0.2, 1.1, Vector3.ZERO, Vector3(-0.2, 0, 0))
	_lamp(Vector3(2.35, 0.84, 0.35), 1.1, 5.5)
	_lamp(Vector3(4.6, 1.87, -4.6), 0.9, 5.0)
	var ph := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.62, 0.46)
	var pm := StandardMaterial3D.new()
	pm.albedo_texture = Mats.tex("res://assets/decals/family_photo.jpg")
	pm.roughness = 0.5
	q.material = pm
	ph.mesh = q
	ph.layers = 2
	ph.position = Vector3(1.0 + TH + 0.03, FLOOR + 1.5, -1.0)
	ph.rotation.y = PI / 2
	add_child(ph)
	for e: Array in [[Vector3(0, 0.25, 0), Vector3(0.7, 0.05, 0.03)], [Vector3(0, -0.25, 0), Vector3(0.7, 0.05, 0.03)], [Vector3(0.33, 0, 0), Vector3(0.05, 0.5, 0.03)], [Vector3(-0.33, 0, 0), Vector3(0.05, 0.5, 0.03)]]:
		var fr := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = e[1]
		bm.material = _m.trim
		fr.mesh = bm
		fr.position = e[0]
		fr.layers = 2
		ph.add_child(fr)
	mark("photo", Vector3(1.25, 1.62, -1.0))
	_key(Vector3(6.88, 1.45, -2.35))
	# мастерская: навигаторы и телефоны
	prop("WoodenTable_01", Vector3(-0.6, 0, -4.45), 0.0, 1.35, Vector3(1.8, 0.55, 0.66))
	_phones()
	prop("metal_toolbox", Vector3(-2.5, 0, -4.4), 0.4)
	prop("old_tyre", Vector3(0.6, 0, 0.5), 0.3, 1.0)
	prop("sledgehammer_01", Vector3(-2.8, 0, -3.2), PI / 2, 1.0, Vector3.ZERO, Vector3(0.18, 0, 0))
	prop("old_military_crate", Vector3(-1.2, 0, 0.45), 0.0, 0.9, Vector3(1.8, 0.3, 0.9))
	mark("navs", Vector3(-0.6, 1.0, -4.3))
	_lamp(Vector3(-2.0, 0.3, 0.4), 1.0, 5.0)
	# последняя
	prop("wooden_table_02", Vector3(-5.0, 0, -4.35), 0.0, 1.35, Vector3(1.14, 0.8, 0.7))
	heads = Node3D.new()
	heads.position = Vector3(-5.0, FLOOR + 1.08, -4.35)
	add_child(heads)
	for h: Array in [["jasur", -0.3, 0.22], ["anora", 0.27, -0.3]]:
		var n: Node3D = Mats.scene("res://assets/characters/%s/%s_head.gltf" % [h[0], h[0]]).instantiate()
		n.position = Vector3(h[1], 0.0, 0.05)
		n.rotation = Vector3(-0.12, h[2], 0.06 * signf(h[1]))
		heads.add_child(n)
		for m: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
			m.layers = 2
	var pool := MeshInstance3D.new()
	var pq := PlaneMesh.new()
	pq.size = Vector2(1.5, 0.92)
	pq.material = Mats.blood("blood_pool_2", 1.0)
	pool.mesh = pq
	pool.position.y = 0.004
	pool.layers = 2
	heads.add_child(pool)
	_lamp(Vector3(-5.0, 1.08, -3.98), 1.5, 5.5, Color(1.0, 0.66, 0.4))
	mark("heads", Vector3(-5.0, 1.35, -4.35))
	prop("WoodenTable_01", Vector3(-6.55, 0, -0.7), PI / 2, 1.1, Vector3(1.8, 0.55, 0.66))
	knife = prop("machete", Vector3(-6.45, 0.62, -0.35), 0.2, 0.62, Vector3.ZERO, Vector3(PI / 2, 0, 0))
	axe = prop("hatchet", Vector3(-6.5, 0.625, -1.0), 0.5, 1.45, Vector3.ZERO, Vector3(PI / 2, 0, 0))
	mark("knife", Vector3(-6.45, 0.85, -0.3))
	mark("axe", Vector3(-6.5, 0.85, -1.05))
	prop("rusted_spade_01", Vector3(-3.3, 0, 0.75), 2.4, 1.0, Vector3.ZERO, Vector3(-0.15, 0, 0))
	prop("Barrel_01", Vector3(-3.6, 0, -4.4), 0.7, 1.0, Vector3(0.6, 0.9, 0.6))
	var fl := Node3D.new()
	fl.position = heads.position + Vector3(0, 0.3, 0.2)
	add_child(fl)
	fl.set_meta("flies", true)
	marks["flies"] = fl
	# звук дома живёт в комнатах
	marks["drip"] = mark("drip_src", Vector3(3.2, 0.4, 3.6))


## Ключ на гвозде у кровати и навесной замок на последней двери.
func _key(at: Vector3) -> void:
	var brass := Mats.flat(Color(0.62, 0.46, 0.16), 0.32, 0.9)
	key = Node3D.new()
	add_child(key)
	key.position = at + Vector3(0, FLOOR, 0)
	var parts := [[_ring(0.016, 0.026), Vector3(0, -0.03, 0), Vector3(0, 0, PI / 2)], [_box(Vector3(0.007, 0.075, 0.009)), Vector3(0, -0.092, 0), Vector3.ZERO],
		[_box(Vector3(0.006, 0.011, 0.02)), Vector3(0, -0.122, 0.011), Vector3.ZERO], [_box(Vector3(0.006, 0.009, 0.014)), Vector3(0, -0.103, 0.009), Vector3.ZERO],
		[_box(Vector3(0.05, 0.008, 0.008)), Vector3(0.02, -0.004, 0), Vector3.ZERO]]
	for q: Array in parts:
		_part(key, q[0], brass, q[1], q[2])
	key.scale = Vector3.ONE * 1.35
	mark("key", at + Vector3(-0.05, FLOOR - 0.09, 0))
	padlock = Node3D.new()
	last_door.add_child(padlock)
	padlock.position = Vector3(0.7, 1.02, 0.055)
	_part(padlock, _box(Vector3(0.075, 0.07, 0.032)), Mats.flat(Color(0.55, 0.44, 0.2), 0.3, 0.85), Vector3(0, -0.05, 0), Vector3.ZERO)
	_part(padlock, _ring(0.02, 0.031), Mats.flat(Color(0.6, 0.6, 0.62), 0.25, 0.95), Vector3(0, -0.008, 0), Vector3(PI / 2, 0, 0))
	_part(padlock, _box(Vector3(0.012, 0.022, 0.034)), Mats.flat(Color(0.02, 0.02, 0.02), 0.6), Vector3(0, -0.055, 0), Vector3.ZERO)


func _ring(a: float, b: float) -> TorusMesh:
	var t := TorusMesh.new()
	t.inner_radius = a
	t.outer_radius = b
	t.rings = 18
	t.ring_segments = 8
	return t


func _box(s: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = s
	return b


func _part(host: Node3D, mesh: PrimitiveMesh, mat: Material, p: Vector3, r: Vector3) -> void:
	var m := MeshInstance3D.new()
	mesh.material = mat
	m.mesh = mesh
	m.position = p
	m.rotation = r
	m.layers = 2
	host.add_child(m)


## Разбросанная обувь: пары мягких «кроссовок» из капсул.
func _shoes(r: RandomNumberGenerator) -> void:
	var cols := [Color(0.45, 0.42, 0.4), Color(0.25, 0.05, 0.05), Color(0.06, 0.08, 0.14), Color(0.5, 0.36, 0.2), Color(0.05, 0.05, 0.05), Color(0.36, 0.2, 0.26)]
	for i in 26:
		var m := MeshInstance3D.new()
		var c := CapsuleMesh.new()
		c.radius = 0.045
		c.height = r.randf_range(0.2, 0.28)
		c.radial_segments = 10
		c.rings = 3
		c.material = Mats.flat(cols[r.randi() % cols.size()], 0.85)
		m.mesh = c
		m.scale = Vector3(1, 1, 0.85)
		m.layers = 2
		m.position = Vector3(r.randf_range(-6.7, -3.2), FLOOR + 0.04 + r.randf() * 0.03, r.randf_range(1.35, 3.1))
		m.rotation = Vector3(PI / 2, r.randf() * TAU, r.randf_range(-0.3, 0.3))
		add_child(m)


## На столе накрытое тряпкой — видно только форму.
func _meat() -> void:
	var m := MeshInstance3D.new()
	var p := PlaneMesh.new()
	p.size = Vector2(1.5, 0.95)
	p.subdivide_width = 24
	p.subdivide_depth = 16
	var a := p.surface_get_arrays(0)
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var n := FastNoiseLite.new()
	n.frequency = 1.6
	n.seed = 4
	for i in v.size():
		var q := v[i]
		var body := exp(-pow(q.z / 0.2, 2.0)) * exp(-pow(q.x / 0.5, 4.0)) * (0.2 + 0.07 * sin(q.x * 7.0))
		var edge := maxf(absf(q.x) / 0.72, absf(q.z) / 0.44)
		v[i].y = body + n.get_noise_2d(q.x * 3.0, q.z * 3.0) * 0.03 - (smoothstep(0.94, 1.05, edge) * 0.24)
	a[Mesh.ARRAY_VERTEX] = v
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	var st := SurfaceTool.new()
	st.create_from(am, 0)
	st.generate_normals()
	st.generate_tangents()
	var out := st.commit()
	var mt: StandardMaterial3D = Mats.pbr("dirty_carpet", 1.6, Color(0.62, 0.55, 0.48)).duplicate()
	mt.metallic = 0.0
	mt.cull_mode = BaseMaterial3D.CULL_DISABLED
	out.surface_set_material(0, mt)
	m.mesh = out
	m.layers = 2
	m.position = Vector3(3.1, FLOOR + 1.02, 3.42)
	m.rotation.y = 0.05
	add_child(m)
	var k := MeshKit.new()
	k.decal(Mats.blood("blood_pool_1", 0.8, 0.9), Vector3(3.3, FLOOR + 1.29, 3.42), Vector2(0.5, 0.42), Vector3.UP, 0.4)
	k.commit(self, 2, false)


func _phones() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 31
	var dark := Mats.flat(Color(0.02, 0.02, 0.025), 0.15, 0.1)
	for i in 21:
		var m := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = Vector3(0.078, 0.009, 0.155) if i % 3 else Vector3(0.13, 0.016, 0.085)
		b.material = dark
		m.mesh = b
		m.layers = 2
		m.position = Vector3(-0.6 + r.randfn(0.0, 0.34), FLOOR + 0.752 + 0.011 * (i % 5), -4.42 + r.randfn(0.0, 0.11))
		m.rotation = Vector3(r.randf_range(-0.1, 0.1), r.randf() * TAU, r.randf_range(-0.1, 0.1))
		add_child(m)
	var p := MeshInstance3D.new()
	var bx := BoxMesh.new()
	bx.size = Vector3(0.2, 0.125, 0.015)
	bx.material = dark
	p.mesh = bx
	p.layers = 2
	p.position = Vector3(-0.5, FLOOR + 0.86, -4.3)
	p.rotation = Vector3(-0.5, 0.25, 0)
	add_child(p)
	var q := QuadMesh.new()
	q.size = Vector2(0.185, 0.11)
	var mt := StandardMaterial3D.new()
	mt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mt.albedo_texture = Mats.tex("res://assets/decals/nav_left.png")
	q.material = mt
	var s := MeshInstance3D.new()
	s.name = "screen"
	s.mesh = q
	s.position.z = 0.0085
	s.layers = 2
	s.visible = false
	p.add_child(s)
	var l := OmniLight3D.new()
	l.name = "glow"
	l.light_color = Color(0.95, 0.7, 0.3)
	l.omni_range = 2.2
	l.light_energy = 0.55
	l.position.z = 0.2
	l.visible = false
	p.add_child(l)
	marks["live_nav"] = p


func live_nav(on: bool) -> void:
	var p: Node3D = marks.live_nav
	(p.get_node("screen") as Node3D).visible = on
	(p.get_node("glow") as Node3D).visible = on


func _yard() -> void:
	porch = OmniLight3D.new()
	porch.position = Vector3(-4, 2.45, 5.7)
	porch.light_color = Color(1.0, 0.68, 0.34)
	porch.light_energy = 1.5
	porch.omni_range = 11.0
	porch.omni_attenuation = 1.2
	porch.shadow_enabled = Settings.p("extra_lights")
	porch.light_volumetric_fog_energy = 1.4
	add_child(porch)
	var bulb := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.05
	s.height = 0.12
	s.material = Mats.flat(Color(1.0, 0.75, 0.42), 0.4, 0.0, 6.0)
	bulb.mesh = s
	bulb.position = porch.position + Vector3(0, 0.08, 0)
	bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(bulb)
	# тёплые щели окон — видно издалека, изнутри плоскость не рисуется
	for x: float in [2.0, 5.0]:
		var w := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(0.95, 0.9)
		q.material = Mats.flat(Color(0.95, 0.52, 0.2), 0.8, 0.0, 0.75)
		w.mesh = q
		w.position = Vector3(x, FLOOR + 1.4, 5.0)
		w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(w)
	var y := -FLOOR
	for q: Array in [["Barrel_01", Vector3(-8.0, y, 4.4), 0.2, 1.0], ["Barrel_01", Vector3(-8.5, y, 5.0), 1.0, 1.0], ["wooden_crate_01", Vector3(-8.4, y, 3.6), 1.3, 1.5], ["wooden_crate_01", Vector3(-8.4, y + 0.52, 3.7), 1.1, 1.3], ["old_tyre", Vector3(-7.6, y, 5.5), 0.6, 1.2],
		["Barrel_01", Vector3(8.0, y, 4.5), 0.2, 1.0], ["old_military_crate", Vector3(8.5, y, 3.6), 1.4, 1.0], ["old_military_crate", Vector3(8.5, y + 0.3, 3.6), 1.5, 0.95], ["old_military_crate", Vector3(8.5, y + 0.58, 3.6), 1.3, 0.9], ["trashbag", Vector3(-2.3, y, 5.8), 0.5, 1.2], ["trashbag", Vector3(-1.7, y, 5.6), 2.5, 1.3],
		["metal_jerrycan", Vector3(-5.6, y, 5.5), 0.4, 1.0], ["old_tyre", Vector3(6.0, y, 6.2), 1.4, 1.1], ["wooden_picnic_table", Vector3(3.6, y, 9.2), 0.3, 0.85], ["rusted_spade_01", Vector3(-3.1, y, 5.25), 0.1, 1.2], ["wooden_bucket_01", Vector3(1.2, y, 5.7), 0.4, 1.0]]:
		var m := prop(q[0], q[1], q[2], q[3])
		m.layers = 1
	var skull := prop("bull_head", Vector3(-4, 2.12, 5.12), 0.0, 1.1)
	skull.layers = 1


func _process(dt: float) -> void:
	_t += dt
	for i in lamps.size():
		var l := lamps[i]
		l.light_energy = dim * l.get_meta("e") * (0.86 + 0.08 * sin(_t * 9.0 + i * 2.0) + 0.06 * sin(_t * 15.7 + i))
	porch.light_energy = 1.5 * (0.9 + 0.1 * sin(_t * 41.0) * float(fmod(_t, 7.0) < 0.6))


## Как до прихода гостей: двери закрыты, ключ, замок и оружие на местах.
func reset() -> void:
	for d: HouseDoor in [front, back, last_door]:
		d.swing(0.0, 0.01, "")
	for n: Node3D in [key, padlock, knife, axe]:
		n.visible = true
	live_nav(false)
	dim = 1.0
