class_name Scatter
extends Node3D
## Массовая растительность на MultiMesh. Один MultiMesh на слой; в него попадают только ячейки рядом с игроком,
## поэтому весь лес — это ~25 вызовов отрисовки, а LOD выбирается для каждого дерева отдельно (в шейдере).

const CELL := 8.0
const STRIDE := 20                  ## 12 — положение, 4 — цвет, 4 — свои данные

class Layer:
	var mmi: MultiMeshInstance3D
	var cells: Dictionary = {}      # Vector2i -> PackedFloat32Array (STRIDE чисел на экземпляр)
	var near := 0.0
	var far := 40.0
	var cap := 512
	var overflow := 0

var layers: Dictionary = {}         # имя -> Layer
var _queue: Array = []
var _last := Vector2(1e9, 1e9)


func add_layer(id: String, mesh: Mesh, near: float, far: float, cap: int, shadow := false) -> Layer:
	var l := Layer.new()
	l.near = near
	l.far = far
	l.cap = cap
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	# белый цвет экземпляра нужен OpenGL-рендереру: без него он портит COLOR вершин, и ветки «взрываются»
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = cap
	mm.visible_instance_count = 0
	mm.custom_aabb = AABB(Vector3(-4000, -100, -4000), Vector3(8000, 260, 8000))
	l.mmi = MultiMeshInstance3D.new()
	l.mmi.name = id
	l.mmi.multimesh = mm
	l.mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	l.mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(l.mmi)
	layers[id] = l
	return l


static func pack(x: Transform3D, c: Color) -> PackedFloat32Array:
	var b := x.basis
	var o := x.origin
	return PackedFloat32Array([b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z, 1.0, 1.0, 1.0, 1.0, c.r, c.g, c.b, c.a])


func put(id: String, x: Transform3D, c: Color) -> void:
	var l: Layer = layers[id]
	var k := Vector2i(floori(x.origin.x / CELL), floori(x.origin.z / CELL))
	if not l.cells.has(k):
		l.cells[k] = PackedFloat32Array()
	l.cells[k].append_array(pack(x, c))


## Обновить слои вокруг точки. Слои идут по очереди, по два за кадр — без рывков.
func track(pos: Vector3, force := false) -> void:
	var p := Vector2(pos.x, pos.z)
	if force or p.distance_squared_to(_last) > 9.0:
		_last = p
		_queue = layers.values()
	var n := _queue.size() if force else 3
	while n > 0 and not _queue.is_empty():
		_fill(_queue.pop_back())
		n -= 1


func _fill(l: Layer) -> void:
	var buf := PackedFloat32Array()
	var r := l.far + 5.0
	var c := Vector2i(floori(_last.x / CELL), floori(_last.y / CELL))
	var n := ceili(r / CELL)
	var diag := CELL * 0.71
	for dy in range(-n, n + 1):
		for dx in range(-n, n + 1):
			var k := Vector2i(c.x + dx, c.y + dy)
			if not l.cells.has(k):
				continue
			var d := _last.distance_to(Vector2((k.x + 0.5) * CELL, (k.y + 0.5) * CELL))
			if d - diag > r or d + diag < l.near - 4.0:
				continue
			buf.append_array(l.cells[k])
	var cnt := buf.size() / STRIDE
	if cnt > l.cap:
		l.overflow = maxi(l.overflow, cnt)
		cnt = l.cap
	buf.resize(l.cap * STRIDE)
	l.mmi.multimesh.buffer = buf
	l.mmi.multimesh.visible_instance_count = cnt


func triangles() -> int:
	var t := 0
	for id: String in layers:
		var l: Layer = layers[id]
		var m := l.mmi.multimesh.mesh
		var f := 0
		for s in m.get_surface_count():
			var a := m.surface_get_arrays(s)
			f += (a[Mesh.ARRAY_INDEX].size() if a[Mesh.ARRAY_INDEX] != null else a[Mesh.ARRAY_VERTEX].size()) / 3
		t += f * l.mmi.multimesh.visible_instance_count
	return t
