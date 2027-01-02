class_name PedestrianManager
extends Node3D
## People walk the real sidewalk graph. The CPU only acts when somebody reaches the end of a leg (a corner, a kerb, a door);
## in between, the vertex shader moves and animates them. That keeps well over a thousand people affordable on an M1.

enum Mode {WALK, WAIT, LEAVE}
const TICK := 0.2
const MAX_LEG := 55.0
const NEAR := 120.0
const PEOPLE: Array[String] = ["man", "woman", "suit", "girl"]
var world: World; var net: RoadNetwork
var target := 800; var alive := 0; var waiting := 0; var crossing := 0; var crossed_on_red := 0
var edge := PackedInt32Array(); var back := PackedByteArray(); var leg := PackedInt32Array(); var mode := PackedByteArray(); var look := PackedInt32Array(); var used := PackedByteArray(); var dog := PackedByteArray()
var speed := PackedFloat32Array(); var start := PackedFloat32Array(); var dur := PackedFloat32Array(); var lateral := PackedFloat32Array(); var yaw := PackedFloat32Array(); var cur := PackedFloat32Array(); var phase := PackedFloat32Array(); var from := PackedVector3Array(); var to := PackedVector3Array()
var mms: Array[MultiMesh] = []; var hero := 25.0; var _stride: Array = []; var _clock := 0.0; var _now := 0.0
var _edges := PackedInt32Array(); var _acc := PackedFloat32Array(); var _centre := Vector3.INF; var _r := 0.0; var _pts: Dictionary = {}

func setup(w: World) -> void:
	world = w; net = w.net
	for p in PEOPLE: _stride.append(w.mats.hero_info[p].stride)
	for n: String in ["man_h0", "woman_h0", "suit_h0", "girl_h0", "man_h1", "woman_h1", "suit_h1", "girl_h1", "ped_l", "dog", "ped_l"]:
		var mm := CityMaterials.instances(w.streamer.model(n)); mm.custom_aabb = AABB(Vector3(-5000, -20, -5000), Vector3(10000, 200, 10000))
		var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.material_override = w.mats.hero(n.get_slice("_", 0)) if n.contains("_h") else w.mats.person; mi.ignore_occlusion_culling = true; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if mms.size() == 10 else (GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if n == "ped_l" or n.ends_with("_h1") else GeometryInstance3D.SHADOW_CASTING_SETTING_ON);      # the last set is the simple shadow of everybody drawn with the light model
		add_child(mi); mms.append(mm)

func apply(q: Dictionary) -> void:
	target = q.people; hero = q.hero * 0.65
	if edge.size() < target:
		for a in [edge, back, leg, mode, look, used, dog, speed, start, dur, lateral, yaw, cur, phase, from, to]: a.resize(target)
		for m in mms: m.instance_count = target

func _path(e: int) -> PackedVector2Array:
	if not _pts.has(e):
		var p: PackedFloat32Array = net.ped_edges[e][5]; var q := PackedVector2Array()
		for i in range(0, p.size(), 2): q.append(Vector2(p[i], p[i + 1]))
		_pts[e] = q
	return _pts[e]

func _plan() -> void:
	var r := minf(world.focus_radius * 0.55, 900.0)
	if _centre.distance_to(world.focus) < r * 0.15 and absf(_r - r) < r * 0.15: return
	_centre = world.focus; _r = r; _edges.clear(); _acc.clear(); var t := 0.0; var c := Vector2(_centre.x, _centre.z)
	for e in net.ped_edges.size():
		var n: Vector2 = net.ped_nodes[net.ped_edges[e][0]]
		if net.ped_edges[e][2] == 1 or n.distance_to(c) > r: continue
		t += minf(n.distance_to(net.ped_nodes[net.ped_edges[e][1]]), 90.0) * (1.3 if net.ped_edges[e][2] == 2 else 1.0); _edges.append(e); _acc.append(t)

func prefill() -> void:
	_plan(); _now = world.time
	for i in edge.size(): if not used[i]: _spawn(i, true)
	_draw()

func _spawn(i: int, anywhere: bool) -> void:
	if _edges.is_empty(): return
	var e := _edges[mini(_acc.bsearch(randf() * _acc[-1]), _edges.size() - 1)]; var q := _path(e); var b := randi() & 1; var k := randi() % (q.size() - 1)
	var park: bool = net.ped_edges[e][2] == 2; var jog := park and randf() < 0.16
	if not used[i]: alive += 1
	used[i] = 1; edge[i] = e; back[i] = b; leg[i] = k; look[i] = randi() % 1024; speed[i] = randf_range(2.5, 3.3) if jog else clampf(randfn(1.35, 0.22), 0.75, 2.0); dog[i] = 1 if (not jog and randf() < (0.10 if park else 0.02)) else 0
	lateral[i] = randf_range(0.12, 0.62); mode[i] = Mode.WALK; _begin(i, _now)
	var f := randf() if anywhere else 0.0; var p := from[i]
	if not anywhere and randf() < 0.4 and not park:              # step out of a doorway instead of appearing on the pavement
		var d := (to[i] - p).normalized(); var side := _house_side(p, d); from[i] = p + side * 2.6; to[i] = p; dur[i] = 2.6 / speed[i]; start[i] = _now; yaw[i] = atan2(side.x, side.z); leg[i] -= 1 if b == 0 else -1; return
	start[i] = _now - dur[i] * f
	if not anywhere and world.camera.global_position.distance_to(p) < 45.0 and world.camera.is_position_in_frustum(p): used[i] = 0; alive -= 1

func _house_side(p: Vector3, d: Vector3) -> Vector3:
	var s := Vector3(-d.z, 0, d.x); return s if world.data.height(p.x + s.x * 4.5, p.z + s.z * 4.5) > world.data.height(p.x - s.x * 4.5, p.z - s.z * 4.5) else -s

func _begin(i: int, t: float) -> void:
	var q := _path(edge[i]); var k := leg[i]; var a := q[k] if back[i] == 0 else q[k + 1]; var b := q[k + 1] if back[i] == 0 else q[k]; var d := (b - a).normalized(); var n := Vector2(-d.y, d.x) * lateral[i]       # everyone keeps right, in their own slot
	var kind: int = net.ped_edges[edge[i]][2]; var y := 2.62 if kind == 1 else 2.75; var A := Vector3(a.x + n.x, y, a.y + n.y); var B := Vector3(b.x + n.x, y, b.y + n.y)
	if mode[i] == Mode.WALK and used[i] and from[i] != Vector3.ZERO and to[i].distance_to(A) < 2.2: A = Vector3(to[i].x, y, to[i].z)          # no teleport at corners
	if A.distance_to(B) > MAX_LEG * maxf(1.0, speed[i]): B = A + (B - A).normalized() * MAX_LEG; leg[i] = k; cur[i] = 1.0
	else: cur[i] = 0.0
	from[i] = A; to[i] = B; var l := A.distance_to(B); dur[i] = maxf(0.05, l / speed[i]); start[i] = t
	if l > 0.05: yaw[i] = atan2(A.x - B.x, A.z - B.z)

func _arrive(i: int, t: float) -> void:
	if mode[i] != Mode.WAIT: phase[i] = fposmod(phase[i] + speed[i] * dur[i] / float(_stride[look[i] & 3][1 if speed[i] > 2.3 else 0]), 1.0)      # the feet carry on where the last leg ended
	if mode[i] == Mode.LEAVE: used[i] = 0; alive -= 1; return
	if mode[i] == Mode.WAIT:
		if _can_cross(edge[i]): mode[i] = Mode.WALK; waiting -= 1; _begin(i, _now)
		else: start[i] = _now; dur[i] = 0.6
		return
	var q := _path(edge[i])
	if cur[i] > 0.5:                                              # long stretch split into several legs
		var goal := q[leg[i] + 1] if back[i] == 0 else q[leg[i]]; var B := Vector3(goal.x, to[i].y, goal.y); var A := to[i]; var l := A.distance_to(B)
		if l > MAX_LEG: B = A + (B - A) / l * MAX_LEG
		else: cur[i] = 0.0
		from[i] = A; to[i] = B; dur[i] = A.distance_to(B) / speed[i]; start[i] = t; return
	var last := leg[i] == q.size() - 2 if back[i] == 0 else leg[i] == 0
	if not last: leg[i] += 1 if back[i] == 0 else -1; _begin(i, t); return
	var kind: int = net.ped_edges[edge[i]][2]
	if to[i].distance_to(_centre) > _r * 1.3: used[i] = 0; alive -= 1; return
	if kind == 0 and randf() < 0.07:                             # go indoors
		var d := (to[i] - from[i]).normalized(); var s := _house_side(to[i], d); mode[i] = Mode.LEAVE; from[i] = to[i]; to[i] = from[i] + s * 2.8; dur[i] = 2.8 / speed[i]; start[i] = t; yaw[i] = atan2(-s.x, -s.z); return
	var node: int = net.ped_edges[edge[i]][1 - back[i]]; var opts := net.ped_adj[node]; var pick := -1; var tot := 0.0
	for o in opts:
		if o == edge[i]: continue
		var w := 1.0 if net.ped_edges[o][2] != 1 else 0.55
		tot += w
		if randf() * tot < w: pick = o
	if pick < 0: back[i] = 1 - back[i]; _begin(i, t); return
	edge[i] = pick; back[i] = 0 if net.ped_edges[pick][0] == node else 1; leg[i] = 0 if back[i] == 0 else _path(pick).size() - 2
	if net.ped_edges[pick][2] == 1 and not _can_cross(pick): mode[i] = Mode.WAIT; waiting += 1; var g := _path(pick); var dd := (g[1] - g[0]) * (1 if back[i] == 0 else -1); yaw[i] = atan2(-dd.x, -dd.y); from[i] = to[i]; start[i] = _now; dur[i] = 0.6; return
	_begin(i, t)
	if net.ped_edges[pick][2] == 1: crossing += 1

func _can_cross(e: int) -> bool:
	var g: int = net.ped_edges[e][3]
	if g < 0: return true                                          # unsignalled corner: drivers yield
	var ph: int = net.ped_edges[e][4]; var t := fmod(_now + net.signals[g] + (0.0 if ph == 1 else 32.0), 64.0); var q := _path(e); var need := q[0].distance_to(q[q.size() - 1]) / 1.2
	return net.signal_state(g, ph, _now) == 0 and t < maxf(4.0, 31.0 - need)          # walk only while the traffic they cross is held

func step(dt: float) -> void:
	_clock -= dt
	if _clock > 0.0: return
	_clock = TICK; _now = world.time; _plan()
	for i in edge.size():
		if not used[i]:
			if alive < target: _spawn(i, false)
			continue
		var left := start[i] + dur[i] - _now
		if left > 2000.0: start[i] -= World.TIME_WRAP; left -= World.TIME_WRAP
		if left <= 0.0: _arrive(i, start[i] + dur[i])
	_draw()

func position_of(i: int) -> Vector3: return from[i].lerp(to[i], clampf((_now - start[i]) / dur[i], 0.0, 1.0)) if mode[i] != Mode.WAIT else from[i]

func _draw() -> void:
	var cam := world.camera.global_position; var b: Array[PackedFloat32Array] = []; var n := PackedInt32Array(); n.resize(11); var fwd := -world.camera.global_basis.z
	for k in 11: b.append(PackedFloat32Array())
	for i in edge.size():
		if not used[i]: continue
		var p := from[i]; var d2 := p.distance_squared_to(cam)
		if d2 > 900.0 and (p - cam).dot(fwd) < 0.2 * sqrt(d2): continue
		var k := (look[i] & 3) + (0 if d2 < hero * hero else 4) if d2 < NEAR * NEAR else 8; var c := cos(yaw[i]); var q := sin(yaw[i]); var h := 0.95 + float(look[i] % 17) * 0.006; var sp := 0.0 if mode[i] == Mode.WAIT else speed[i]; var t0 := fposmod(start[i], 64.0)
		b[k].append_array([c, 0.0, q * h, p.x, 0.0, h, 0.0, p.y, -q, 0.0, c * h, p.z, phase[i], 1.0, 1.0, 1.0, t0, sp, float(look[i]), dur[i]]); n[k] += 1
		if dog[i] and d2 < NEAR * NEAR: b[9].append_array([c, 0.0, q, p.x + c * 0.6 - q * 0.9, 0.0, 1.0, 0.0, p.y, -q, 0.0, c, p.z - q * 0.6 - c * 0.9, 1.0, 1.0, 1.0, 1.0, t0, sp, float(look[i]), dur[i]]); n[9] += 1
	for k in range(4, 8): b[10].append_array(b[k]); n[10] += n[k]
	for k in 11:
		mms[k].visible_instance_count = n[k]
		if n[k]: b[k].resize(mms[k].instance_count * 20); mms[k].buffer = b[k]
