class_name Tent
extends Node3D
## Палатка: модель, стадии сборки, обрушение, «живая» ткань, сквозь которую видны тени.

var kind := "tent_blue"
var stage := 4:                     ## 0 — свёрток, 1 — дно, 2 — дуги, 3 — полог, 4 — готова
	set(v):
		stage = v
		_refresh()
var collapsed := false
var _full: MeshInstance3D
var _flat: MeshInstance3D
var _floor: MeshInstance3D
var _poles: Node3D
var _bag: MeshInstance3D
var _mats: Array[ShaderMaterial] = []
var _body: StaticBody3D


func _ready() -> void:
	_full = _make(kind)
	_flat = _make(kind + "_collapsed")
	var col := Color(0.10, 0.16, 0.11) if kind == "tent_green" else Color(0.09, 0.15, 0.24)
	_floor = MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(2.2, 0.02, 2.1)
	b.material = Mats.flat(col, 0.7)
	_floor.mesh = b
	_floor.position.y = 0.02
	add_child(_floor)
	_poles = Node3D.new()
	add_child(_poles)
	for k in 2:
		var pm := MeshInstance3D.new()
		pm.mesh = _arc(k == 0)
		_poles.add_child(pm)
	_bag = MeshInstance3D.new()
	var c := CapsuleMesh.new()
	c.radius = 0.14
	c.height = 0.72
	c.material = Mats.flat(col.lightened(0.05), 0.75)
	_bag.mesh = c
	_bag.rotation.z = PI / 2.0
	_bag.position.y = 0.14
	add_child(_bag)
	_body = StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var cy := CylinderShape3D.new()
	cy.radius = 1.15
	cy.height = 1.4
	cs.shape = cy
	cs.position.y = 0.7
	_body.add_child(cs)
	add_child(_body)
	_refresh()


func _make(node: String) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var src: ArrayMesh = Mats.prop_mesh(kind, node).duplicate()
	for s in src.get_surface_count():
		var o := src.surface_get_material(s) as BaseMaterial3D
		var p := {"use_tex": o != null and o.albedo_texture != null, "color": o.albedo_color if o else Color(0.1, 0.16, 0.24), "through": 0.85}
		if o and o.albedo_texture:
			p["alb_tex"] = o.albedo_texture
			if o.normal_texture:
				p["nor_tex"] = o.normal_texture
		var sm := Mats.shader("tent", p)
		_mats.append(sm)
		src.surface_set_material(s, sm)
	m.mesh = src
	add_child(m)
	return m


func _arc(first: bool) -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 16
	for i in n:
		for q in 5:
			for e: Array in [[0, 0], [1, 0], [1, 1], [0, 0], [1, 1], [0, 1]]:
				var t: float = (i + int(e[0])) / float(n) * PI
				var a: float = (q + int(e[1])) / 5.0 * TAU
				var r := cos(t) * 1.5
				var c := Vector3(r * 0.72, sin(t) * 1.5, r * 0.72 * (1.0 if first else -1.0))
				var o := Vector3(cos(t), sin(t), 0) * cos(a) + Vector3(0, 0, 1) * sin(a)
				st.set_normal(o)
				st.add_vertex(c + o * 0.012)
	st.set_material(Mats.flat(Color(0.35, 0.36, 0.38), 0.35, 0.8))
	return st.commit()


func _refresh() -> void:
	if _full == null:
		return
	_full.visible = stage >= 3 and not collapsed
	_full.scale = Vector3(1, 0.9, 1) if stage == 3 else Vector3.ONE
	_flat.visible = collapsed
	_floor.visible = stage in [1, 2]
	_poles.visible = stage == 2
	_bag.visible = stage == 0
	_body.process_mode = Node.PROCESS_MODE_INHERIT if stage >= 3 and not collapsed else Node.PROCESS_MODE_DISABLED


func solid(on: bool) -> void:
	_body.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED


func collapse() -> void:
	collapsed = true
	_refresh()


func shake(v: float) -> void:
	for m in _mats:
		m.set_shader_parameter("flap", v)


## Купол палатки изнутри (сцена 6): гладкая ткань без окон, дуги, швы и молния. Тень не отбрасывает,
## поэтому лампа снаружи просвечивает ткань и рисует на ней силуэты тех, кто проходит мимо.
static func dome(radius: float, h: float, color: Color) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var nu := 48
	var nv := 16
	var at := func(u: float, v: float) -> Vector3:
		var a := u * TAU
		# между дугами ткань слегка проваливается
		var sag := 1.0 - 0.055 * absf(sin(a * 2.0 + PI / 2.0)) * sin(v * PI)
		var r := cos(v * PI / 2.0) * radius * sag
		var sq := 1.0 / pow(pow(absf(cos(a)), 3.2) + pow(absf(sin(a)), 3.2), 1.0 / 3.2)
		return Vector3(cos(a) * r * sq * 0.92, pow(sin(v * PI / 2.0), 0.86) * h * sag, sin(a) * r * sq * 0.92)
	for j in nv:
		for i in nu:
			for e: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]:
				var u := (i + e.x) / nu
				var v := (j + e.y) / nv
				st.set_uv(Vector2(u, v))
				st.set_smooth_group(1)
				st.add_vertex(at.call(u, minf(v, 0.995)))
	st.index()
	st.generate_normals()
	var m := MeshInstance3D.new()
	var mesh := st.commit()
	mesh.surface_set_material(0, Mats.shader("tent", {"use_tex": false, "color": color, "through": 1.0, "flap": 0.0, "lining": 1.0}))
	m.mesh = mesh
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return m
