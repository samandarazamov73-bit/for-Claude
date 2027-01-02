class_name VesselManager
extends Node3D
## Ferries, cargo, tugs and pleasure craft on validated routes, each trailing a ribbon wake.

const WAKE := {"ferry_big": [16.0, 46.0, 1.0], "ferry": [7.0, 30.0, 1.0], "cargo": [22.0, 60.0, 0.8], "tug": [8.0, 22.0, 0.8], "barge": [12.0, 26.0, 0.45], "speedboat": [2.6, 16.0, 1.0], "sailboat": [2.0, 6.0, 0.35]}
class Boat:
	var node: MeshInstance3D; var wake: MeshInstance3D; var curve := Curve3D.new(); var len := 0.0; var s := 0.0; var dir := 1.0; var v := 0.0; var speed := 0.0; var loop := false; var wait := 0.0; var kind := ""; var trail: Array[Vector4] = []; var clock := 0.0; var phase := 0.0; var yaw := 0.0
var world: World; var boats: Array[Boat] = []

func setup(w: World) -> void:
	world = w
	for r: Dictionary in w.data.routes:
		var copies := 2 if r.kind in ["ferry", "sailboat", "speedboat"] else 1
		for c in copies:
			var b := Boat.new(); b.kind = r.kind; b.speed = r.speed; b.loop = r.loop; var p: Array = r.p
			for i in range(0, p.size(), 2): b.curve.add_point(Vector3(p[i], 0, p[i + 1]))
			b.len = b.curve.get_baked_length(); b.s = b.len * fmod(0.37 + 0.5 * c + boats.size() * 0.13, 1.0); b.phase = boats.size() * 1.7; b.v = b.speed
			if r.name == "hudson_up": b.s = b.len * 0.42
			if r.name == "staten": b.s = b.len * 0.06
			b.node = MeshInstance3D.new(); b.node.mesh = w.streamer.model(r.kind); b.node.material_override = w.mats.prop; b.node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; b.node.name = r.name + str(c); add_child(b.node)
			b.wake = MeshInstance3D.new(); b.wake.mesh = ArrayMesh.new(); b.wake.material_override = w.mats.wake; b.wake.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(b.wake); boats.append(b)
			var end := b.s; var from := end - b.speed * 38.0 if b.loop else maxf(0.0, end - b.speed * 38.0)
			b.s = from
			while b.s < end: b.s += b.speed * 0.5; _trail(b)
			b.s = fposmod(b.s, b.len); _pose(b)

func _pose(b: Boat) -> void:
	var t := b.curve.sample_baked_with_rotation(clampf(b.s, 0.0, b.len), true); var p := t.origin; var q := b.curve.sample_baked(clampf(b.s + 6.0 * b.dir, 0.0, b.len)); var d := q - p
	if d.length() > 0.5: b.yaw = lerp_angle(b.yaw, atan2(-d.x, -d.z), 0.06) if b.node.position != Vector3.ZERO else atan2(-d.x, -d.z)
	var small := b.kind in ["speedboat", "sailboat", "ferry", "tug"]; var k := world.time; var a := 0.035 if small else 0.006
	b.node.basis = Basis.from_euler(Vector3(sin(k * 0.9 + b.phase) * a + (0.07 if b.kind == "speedboat" else 0.0), b.yaw, sin(k * 1.1 + b.phase * 2.0) * a + (0.14 if b.kind == "sailboat" else 0.0))); b.node.position = Vector3(p.x, sin(k * 0.8 + b.phase) * (0.16 if small else 0.05), p.z)

func _trail(b: Boat) -> void:
	var p := b.curve.sample_baked(fposmod(b.s, b.len) if b.loop else clampf(b.s, 0.0, b.len))
	if not b.trail.is_empty() and Vector2(p.x - b.trail[0].x, p.z - b.trail[0].y).length() > b.speed * 2.0 + 10.0: b.trail.clear()          # moved to the other end of its route: no wake across the harbour
	b.trail.push_front(Vector4(p.x, p.z, world.time, b.v / b.speed))
	if b.trail.size() > 76: b.trail.pop_back()

func step(dt: float) -> void:
	for b in boats:
		if b.wait > 0.0:
			b.wait -= dt; b.v = move_toward(b.v, 0.0, dt)
			if b.wait <= 0.0: b.dir = -b.dir if b.kind != "cargo" and b.kind != "barge" else b.dir
		else:
			var left := b.len - b.s if b.dir > 0.0 else b.s; var goal := b.speed if b.loop else minf(b.speed, 0.6 + left * 0.06); b.v = move_toward(b.v, goal, dt * 0.5); b.s += b.v * b.dir * dt
			if b.loop: b.s = fposmod(b.s, b.len)
			elif left < 2.0:
				if b.kind in ["cargo", "barge"]: b.s = 0.0; b.trail.clear()        # through traffic re-enters beyond the haze
				else: b.wait = randf_range(14, 30); if b.kind == "ferry_big": world.audio.event("shiphorn", b.node.position, 900.0)
		_pose(b); b.clock -= dt
		if b.clock <= 0.0: b.clock = 0.5; _trail(b); _ribbon(b)

func _ribbon(b: Boat) -> void:
	var n := b.trail.size(); var m := b.wake.mesh as ArrayMesh; m.clear_surfaces()
	if n < 3: return
	var w: Array = WAKE[b.kind]; var v := PackedVector3Array(); var uv := PackedVector2Array(); var c := PackedColorArray(); var ix := PackedInt32Array(); var life := maxf(21.0, n * 0.5)
	for i in n:
		var p := b.trail[i]; var q := b.trail[mini(i + 1, n - 1)]; var o := b.trail[maxi(i - 1, 0)]; var d := Vector2(o.x - q.x, o.y - q.y).normalized(); var s := Vector2(-d.y, d.x); var age := i * 0.5; var hw: float = lerpf(w[0], w[1] * 1.9, pow(age / life, 0.8)) * 0.5; var k: float = w[2] * p.w * (1.0 - age / life) * minf(1.0, 0.35 + age * 0.6)
		for e in [-1.0, 0.0, 1.0]: v.append(Vector3(p.x + s.x * hw * e, 0.12, p.y + s.y * hw * e)); uv.append(Vector2(e * 0.5 + 0.5, age)); c.append(Color(maxf(0.0, k), 0, 0))
		if i < n - 1: for e in 2: var a := i * 3 + e; ix.append_array([a, a + 1, a + 4, a, a + 4, a + 3])
	var arr := []; arr.resize(Mesh.ARRAY_MAX); arr[Mesh.ARRAY_VERTEX] = v; arr[Mesh.ARRAY_TEX_UV] = uv; arr[Mesh.ARRAY_COLOR] = c; arr[Mesh.ARRAY_INDEX] = ix; m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
