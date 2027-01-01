class_name StreetLife
extends Node3D
## Small moving things that are neither traffic nor pedestrians: slewing cranes, gulls, a harbour helicopter.

var world: World; var gulls: MultiMesh; var heli: MeshInstance3D; var cranes: Array = []; var flocks: Array[Vector3] = [Vector3(-180, 26, 330), Vector3(560, 20, 120), Vector3(1250, 34, 30), Vector3(-420, 24, -300)]

func setup(w: World) -> void:
	world = w; gulls = MultiMesh.new(); gulls.transform_format = MultiMesh.TRANSFORM_3D; gulls.use_custom_data = true; gulls.mesh = w.streamer.model("gull"); gulls.instance_count = 44; gulls.custom_aabb = AABB(Vector3(-3000, 0, -3000), Vector3(6000, 200, 6000))
	for i in 44: gulls.set_instance_custom_data(i, Color(0, 0, randf(), 0))
	var mi := MultiMeshInstance3D.new(); mi.multimesh = gulls; mi.material_override = w.mats.prop; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(mi)
	heli = MeshInstance3D.new(); heli.mesh = w.streamer.model("helicopter"); heli.material_override = w.mats.prop; add_child(heli)
	for c in w.streamer._scaled: if c is MultiMeshInstance3D and (c as MultiMeshInstance3D).multimesh.mesh == w.streamer.model("crane"): var l := []; for i in c.multimesh.instance_count: l.append(c.multimesh.get_instance_transform(i)); cranes.append([c.multimesh, l])

func step(_dt: float) -> void:
	var t := world.time; var a := t * 0.045; heli.position = Vector3(480 + cos(a) * 1500, 290 + sin(a * 2.0) * 40, -150 + sin(a) * 1050); heli.rotation = Vector3(-0.08, atan2(sin(a) * 1500, -cos(a) * 1050), 0.10)
	var cam := world.camera.global_position
	if cam.y < 260.0:
		for i in 44: var f := flocks[i % 4]; var r := 14.0 + (i * 7 % 40); var q := t * (0.24 + (i % 5) * 0.03) + i * 1.9; var p := f + Vector3(cos(q) * r, sin(q * 1.7 + i) * 5.0 + (i % 7), sin(q) * r * 0.8); gulls.set_instance_transform(i, Transform3D(Basis.from_euler(Vector3(0, atan2(sin(q), -cos(q) * 0.8), 0.25)).scaled(Vector3.ONE * 1.1), p))
	for c in cranes:
		for i in c[1].size(): var x: Transform3D = c[1][i]; (c[0] as MultiMesh).set_instance_transform(i, Transform3D(x.basis.rotated(Vector3.UP, sin(t * 0.02 + x.origin.x) * 1.3), x.origin))
