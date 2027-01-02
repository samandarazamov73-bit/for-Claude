## Converts the output of tools/pipeline/meshy_import.py into meshes with two levels of detail and baked walk frames.
## Usage: godot --headless --path . --script res://bake/bake_hero.gd -- <dir>
extends SceneTree

const FAR := {"taxi": 1000, "sedan": 1000, "suv": 1000, "van": 900, "truck": 1200, "bus": 1000, "man": 900, "woman": 900, "suit": 900, "girl": 900}

func _init() -> void:
	var src := OS.get_cmdline_user_args()[0]; var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(src + "/meta.json"))
	for n: String in FAR:
		var f := FileAccess.open(src + "/%s.bin" % n, FileAccess.READ); var nv := f.get_32(); var ni := f.get_32(); var a := []; a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = f.get_buffer(nv * 12).to_vector3_array(); a[Mesh.ARRAY_NORMAL] = f.get_buffer(nv * 12).to_vector3_array(); a[Mesh.ARRAY_TEX_UV] = f.get_buffer(nv * 8).to_vector2_array(); a[Mesh.ARRAY_TEX_UV2] = f.get_buffer(nv * 8).to_vector2_array(); var ix := f.get_buffer(ni * 4).to_int32_array()
		for i in range(0, ni, 3): var t := ix[i]; ix[i] = ix[i + 2]; ix[i + 2] = t              # glTF winds the other way
		a[Mesh.ARRAY_INDEX] = ix; var im := ImporterMesh.new(); im.add_surface(Mesh.PRIMITIVE_TRIANGLES, a); im.generate_lods(60.0, 25.0, [])
		var best := ix; var want: int = FAR[n] * 3
		for l in im.get_surface_lod_count(0): var q := im.get_surface_lod_indices(0, l); if absi(q.size() - want) < absi(best.size() - want): best = q
		_save(a, ix, n + "_h0"); _save(a, best, n + "_h1"); print(n, " ", ix.size() / 3, " -> ", best.size() / 3)
		if meta[n].has("walk"):
			var raw := FileAccess.get_file_as_bytes(src + "/%s_anim.f32" % n).to_float32_array(); var rows := raw.size() / 3 / nv; var px := PackedFloat32Array(); px.resize(nv * rows * 4)
			for i in nv * rows: px[i * 4] = raw[i * 3]; px[i * 4 + 1] = raw[i * 3 + 1]; px[i * 4 + 2] = raw[i * 3 + 2]; px[i * 4 + 3] = 1.0
			var img := Image.create_from_data(nv, rows, false, Image.FORMAT_RGBAF, px.to_byte_array()); img.convert(Image.FORMAT_RGBAH); ResourceSaver.save(ImageTexture.create_from_image(img), "res://assets/models/%s_anim.res" % n, ResourceSaver.FLAG_COMPRESS)
	var o := FileAccess.open("res://assets/data/hero.json", FileAccess.WRITE); o.store_string(JSON.stringify(meta, "\t")); o.close(); quit()

func _save(a: Array, ix: PackedInt32Array, n: String) -> void:
	var map := {}; var keep := PackedInt32Array(); var j := PackedInt32Array(); j.resize(ix.size())
	for i in ix.size():
		if not map.has(ix[i]): map[ix[i]] = keep.size(); keep.append(ix[i])
		j[i] = map[ix[i]]
	var b := []; b.resize(Mesh.ARRAY_MAX); var v := PackedVector3Array(); var m := PackedVector3Array(); var u := PackedVector2Array(); var w := PackedVector2Array()
	for k in keep: v.append(a[Mesh.ARRAY_VERTEX][k]); m.append(a[Mesh.ARRAY_NORMAL][k]); u.append(a[Mesh.ARRAY_TEX_UV][k]); w.append(a[Mesh.ARRAY_TEX_UV2][k])
	b[Mesh.ARRAY_VERTEX] = v; b[Mesh.ARRAY_NORMAL] = m; b[Mesh.ARRAY_TEX_UV] = u; b[Mesh.ARRAY_TEX_UV2] = w; b[Mesh.ARRAY_INDEX] = j
	var mesh := ArrayMesh.new(); mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, b); ResourceSaver.save(mesh, "res://assets/models/%s.res" % n, ResourceSaver.FLAG_COMPRESS)
