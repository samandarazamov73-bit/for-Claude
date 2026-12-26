extends SceneTree
## Собирает assets/anim/*.bin (кватернионы из Rocketbox) в библиотеки анимаций assets/anim/people.res
## запуск: godot --headless --path . -s tools/build_anim_library.gd -- ПАПКА_BIN
const LOOPLESS := ["m_door", "m_work_once"]

func _init() -> void:
	var dir: String = OS.get_cmdline_user_args()[0]
	var ps: PackedScene = load("res://assets/characters/saman/saman.gltf")
	var inst := ps.instantiate()
	var sk: Skeleton3D = inst.find_children("*", "Skeleton3D", true, false)[0]
	var pel := sk.find_bone("Bip01 Pelvis")
	print("skeleton path ", inst.get_path_to(sk), " bones ", sk.get_bone_count(), " pelvis parent ", sk.get_bone_parent(pel), " rest ", sk.get_bone_rest(pel).origin, " global ", sk.get_bone_global_rest(pel).origin)
	var parent_inv := Transform3D()
	if sk.get_bone_parent(pel) >= 0: parent_inv = sk.get_bone_global_rest(sk.get_bone_parent(pel)).affine_inverse()
	var lib := AnimationLibrary.new()
	var speeds := {}
	for f in DirAccess.get_files_at(dir):
		if not f.ends_with(".bin"): continue
		var fa := FileAccess.open(dir + "/" + f, FileAccess.READ)
		var n := fa.get_32()
		var hd: Dictionary = JSON.parse_string(fa.get_buffer(n).get_string_from_utf8())
		var bones: Array = hd.bones
		var frames: int = hd.frames
		var q := fa.get_buffer(frames * bones.size() * 16).to_float32_array()
		var t := fa.get_buffer(frames * 12).to_float32_array()
		var an := Animation.new()
		an.length = (frames - 1) / 15.0
		an.loop_mode = Animation.LOOP_NONE if hd.clip in LOOPLESS else Animation.LOOP_LINEAR
		for b in bones.size():
			var bi := sk.find_bone(bones[b])
			if bi < 0: continue
			var tr := an.add_track(Animation.TYPE_ROTATION_3D)
			an.track_set_path(tr, "Rig/Skeleton3D:" + str(bones[b]))
			var last := Quaternion(9, 9, 9, 9)
			for i in frames:
				var o := (i * bones.size() + b) * 4
				var rq := Quaternion(q[o + 1], q[o + 2], q[o + 3], q[o]).normalized()
				if bones[b] == "Bip01 Pelvis": rq = (parent_inv.basis.get_rotation_quaternion() * rq).normalized()
				if i == 0 or i == frames - 1 or last.angle_to(rq) > 0.004:
					an.rotation_track_insert_key(tr, i / 15.0, rq); last = rq
		var pt := an.add_track(Animation.TYPE_POSITION_3D)
		an.track_set_path(pt, "Rig/Skeleton3D:Bip01 Pelvis")
		for i in frames: an.position_track_insert_key(pt, i / 15.0, parent_inv * Vector3(t[i * 3], t[i * 3 + 1], t[i * 3 + 2]))
		lib.add_animation(hd.clip, an)
		speeds[hd.clip] = snappedf(hd.speed, 0.01)
	lib.set_meta("speeds", speeds)
	print(ResourceSaver.save(lib, "res://assets/anim/people.res", ResourceSaver.FLAG_COMPRESS), " clips ", lib.get_animation_list().size(), " ", speeds)
	inst.free()
	quit()
