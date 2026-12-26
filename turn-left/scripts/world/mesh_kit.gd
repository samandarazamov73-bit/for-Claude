class_name MeshKit
extends RefCounted
## Строитель статики: собирает коробки в один меш на материал (мало вызовов отрисовки) и параллельно копит коллизии.

var _st: Dictionary = {}            # Material -> SurfaceTool
var shapes: Array = []              # [Transform3D, Vector3]


func box(mat: Material, c: Vector3, s: Vector3, basis := Basis(), solid := true, faces := 63) -> void:
	if not _st.has(mat):
		var n := SurfaceTool.new()
		n.begin(Mesh.PRIMITIVE_TRIANGLES)
		_st[mat] = n
	var st: SurfaceTool = _st[mat]
	var h := s / 2.0
	var dirs := [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]
	for i in 6:
		if faces & (1 << i) == 0:
			continue
		var n: Vector3 = dirs[i]
		var u: Vector3
		var v: Vector3
		match i:
			0: u = Vector3.FORWARD; v = Vector3.UP
			1: u = Vector3.BACK; v = Vector3.UP
			2: u = Vector3.RIGHT; v = Vector3.FORWARD
			3: u = Vector3.RIGHT; v = Vector3.BACK
			4: u = Vector3.RIGHT; v = Vector3.UP
			_: u = Vector3.LEFT; v = Vector3.UP
		var o := n * h.dot(n.abs())
		var hu := h.dot(u.abs())
		var hv := h.dot(v.abs())
		var q := [o - u * hu - v * hv, o + u * hu - v * hv, o + u * hu + v * hv, o - u * hu + v * hv]
		var base := Vector2((c).dot(u), -(c).dot(v))
		for k: int in [0, 2, 1, 0, 3, 2]:
			var p: Vector3 = q[k]
			st.set_normal(basis * n)
			st.set_tangent(Plane(basis * u, 1.0))
			st.set_uv(base + Vector2(p.dot(u), -p.dot(v)))
			st.add_vertex(c + basis * p)
	if solid:
		shapes.append([Transform3D(basis, c), s])


## Плоская накладка (кровь, фото): лежит на поверхности с нормалью n.
func decal(mat: Material, c: Vector3, size: Vector2, n: Vector3, spin := 0.0) -> void:
	if not _st.has(mat):
		var t := SurfaceTool.new()
		t.begin(Mesh.PRIMITIVE_TRIANGLES)
		_st[mat] = t
	var st: SurfaceTool = _st[mat]
	var up := Vector3.FORWARD if absf(n.y) > 0.9 else Vector3.UP
	var u := up.cross(n).normalized().rotated(n, spin)
	var v := n.cross(u)
	var q := [c - u * size.x / 2 - v * size.y / 2, c + u * size.x / 2 - v * size.y / 2, c + u * size.x / 2 + v * size.y / 2, c - u * size.x / 2 + v * size.y / 2]
	var uv := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
	for k: int in [0, 2, 1, 0, 3, 2]:
		st.set_normal(n)
		st.set_tangent(Plane(u, 1.0))
		st.set_uv(uv[k])
		st.add_vertex(q[k])


func commit(parent: Node3D, layers := 1, shadow := true, surface := "wood") -> void:
	for m: Material in _st:
		var mi := MeshInstance3D.new()
		mi.mesh = (_st[m] as SurfaceTool).commit()
		mi.material_override = m
		mi.layers = layers
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mi)
	_st.clear()
	if shapes.is_empty():
		return
	var b := StaticBody3D.new()
	b.set_meta("surface", surface)
	for e: Array in shapes:
		var cs := CollisionShape3D.new()
		var bx := BoxShape3D.new()
		bx.size = e[1]
		cs.shape = bx
		cs.transform = e[0]
		b.add_child(cs)
	parent.add_child(b)
	shapes.clear()


## Треугольник (фронтон крыши), видимый с обеих сторон.
func tri(mat: Material, a: Vector3, b: Vector3, c: Vector3) -> void:
	if not _st.has(mat):
		var t := SurfaceTool.new()
		t.begin(Mesh.PRIMITIVE_TRIANGLES)
		_st[mat] = t
	var st: SurfaceTool = _st[mat]
	var n := (c - a).cross(b - a).normalized()
	for f in 2:
		for p: Vector3 in ([a, b, c] if f == 0 else [a, c, b]):
			st.set_normal(n if f == 0 else -n)
			st.set_tangent(Plane(Vector3.BACK, 1.0))
			st.set_uv(Vector2(p.z + p.x, -p.y))
			st.add_vertex(p)
