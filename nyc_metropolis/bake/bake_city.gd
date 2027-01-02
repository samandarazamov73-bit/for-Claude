## Converts the pipeline output (tools/pipeline, *.bin / *.json) into native Godot resources.
## Usage: godot --headless --path . --script res://bake/bake_city.gd -- <pipeline_out_dir>
extends SceneTree

const FLAGS := Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES | (Mesh.ARRAY_CUSTOM_RG_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)

func _init() -> void:
	var src := OS.get_cmdline_user_args()[0]
	var index := {"city": {}, "models": []}
	var total := 0
	for f in DirAccess.get_files_at("res://assets/city"): DirAccess.remove_absolute("res://assets/city/" + f)          # the set of chunks may have changed
	for f in DirAccess.get_files_at(src + "/mesh"):
		if not f.ends_with(".bin"): continue
		var n := f.get_basename()
		var occ := n.begins_with("occ_")
		var r := _mesh(src + "/mesh/" + f, occ)
		if r.is_empty(): continue
		var dst := ("res://assets/models/%s.res" % n.substr(2)) if n.begins_with("m_") else ("res://assets/city/%s.res" % n)
		ResourceSaver.save(r.res, dst, ResourceSaver.FLAG_COMPRESS)
		total += r.tris
		if n.begins_with("m_"): index.models.append(n.substr(2))
		else: index.city[n] = {"o": r.origin, "t": r.tris}
	index.merge(JSON.parse_string(FileAccess.get_file_as_string(src + "/bounds.json")))
	var maps: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(src + "/maps.json"))
	for m in maps.maps:
		var img := Image.create_from_data(int(m.w), int(m.h), false, Image.FORMAT_RH if m.name == "sun_near" else Image.FORMAT_RGH, FileAccess.get_file_as_bytes(src + "/%s.rgh" % m.name))
		ResourceSaver.save(ImageTexture.create_from_image(img), "res://assets/data/%s.res" % m.name, ResourceSaver.FLAG_COMPRESS)
	ResourceSaver.save(ImageTexture.create_from_image(Image.create_from_data(int(maps.trees.w), int(maps.trees.h), false, Image.FORMAT_R8, FileAccess.get_file_as_bytes(src + "/tree_sun.r8"))), "res://assets/data/tree_sun.res", ResourceSaver.FLAG_COMPRESS)
	index["maps"] = maps
	_store("res://assets/data/index.dat", index)
	_store("res://assets/data/height.dat", FileAccess.get_file_as_bytes(src + "/height.u16"))
	_store("res://assets/data/land.dat", FileAccess.get_file_as_bytes(src + "/land.u8"))
	_store("res://assets/data/network.dat", _pack_network(JSON.parse_string(FileAccess.get_file_as_string(src + "/network.json"))))
	# chunked instance lists: {kind: {chunk: PackedFloat32Array[x,y,z,yaw,scale,a,b]}}
	var props := {}
	for file in ["props.json", "roofprops.json", "ringprops.json"]:
		var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(src + "/" + file))
		for k in d:
			for p in d[k]: _put(props, k, p[0], p[1], p[2], p[3], p[4], p[5] if p.size() > 5 else 0.0, p[6] if p.size() > 6 else 0.0)
	var life: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(src + "/life.json"))
	for k in life.props:
		for p in life.props[k]: _put(props, k, p[0], p[4], p[1], p[2], p[3], 0.0, 0.0)
	_store("res://assets/data/props.dat", props)
	_store("res://assets/data/routes.dat", life.routes)
	print("baked %d city meshes, %d models, %d triangles" % [index.city.size(), index.models.size(), total])
	quit()

func _put(d: Dictionary, k: String, x: float, y: float, z: float, yaw: float, s: float, a: float, b: float) -> void:
	var c := Vector2i(floori(x / 256.0), floori(z / 256.0))
	if not d.has(k): d[k] = {}
	if not d[k].has(c): d[k][c] = PackedFloat32Array()
	d[k][c].append_array([x, y, z, yaw, s, a, b])

func _pack_network(n: Dictionary) -> Dictionary:
	for e in n.edges: e.p = PackedFloat32Array(e.p)
	for e in n.ped_edges: e[5] = PackedFloat32Array(e[5]); e[6] = PackedFloat32Array(e[6])
	return n

func _store(path: String, v: Variant) -> void:
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	f.store_var(v)
	f.close()

func _mesh(path: String, occ: bool) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f.get_buffer(4).get_string_from_ascii() != "NYCM": return {}
	var nv := f.get_32(); var ni := f.get_32()
	var o := Vector3(f.get_float(), f.get_float(), f.get_float())
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = f.get_buffer(nv * 12).to_vector3_array()
	a[Mesh.ARRAY_NORMAL] = f.get_buffer(nv * 12).to_vector3_array()
	a[Mesh.ARRAY_TEX_UV] = f.get_buffer(nv * 8).to_vector2_array()
	var cb := f.get_buffer(nv * 4); var col := PackedColorArray(); col.resize(nv)
	for i in nv: col[i] = Color8(cb[i * 4], cb[i * 4 + 1], cb[i * 4 + 2], cb[i * 4 + 3])
	a[Mesh.ARRAY_COLOR] = col
	# four bytes per vertex stored as two floats: the Compatibility renderer of Godot 4.5 reads only the first byte of RGBA8 custom data
	var kb := f.get_buffer(nv * 4); var cu := PackedFloat32Array(); cu.resize(nv * 2)
	for i in nv: cu[i * 2] = kb[i * 4] + kb[i * 4 + 1] * 256; cu[i * 2 + 1] = kb[i * 4 + 2] + kb[i * 4 + 3] * 256
	a[Mesh.ARRAY_CUSTOM0] = cu
	a[Mesh.ARRAY_INDEX] = f.get_buffer(ni * 4).to_int32_array()
	if occ:
		var q := ArrayOccluder3D.new(); q.set_arrays(a[Mesh.ARRAY_VERTEX], a[Mesh.ARRAY_INDEX])
		return {"res": q, "origin": o, "tris": ni / 3}
	# weld identical vertices, then order for the GPU vertex cache
	var st := SurfaceTool.new()
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, FLAGS)
	return {"res": m, "origin": o, "tris": ni / 3}
