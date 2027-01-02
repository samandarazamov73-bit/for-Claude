class_name TrafficManager
extends Node3D
## Centralised traffic: every vehicle is a row in parallel arrays (no nodes, no physics). Vehicles queue in lanes,
## follow their leader with the Intelligent Driver Model, obey signals and reserve space beyond a junction before entering it.

enum {SEDAN, TAXI, SUV, VAN, TRUCK, BUS, AMBULANCE, FIRETRUCK, CYCLIST, MIXER}
const MODEL: Array[String] = ["sedan", "taxi", "suv", "van", "truck", "bus", "ambulance", "firetruck", "cyclist", "mixer"]
const LEN: Array[float] = [4.75, 4.8, 4.9, 5.9, 7.6, 12.2, 6.0, 10.2, 1.8, 8.0]
const ACC: Array[float] = [2.2, 2.5, 2.0, 1.7, 1.2, 1.0, 2.0, 1.4, 1.2, 1.0]
const VMAX: Array[float] = [1.0, 1.08, 1.0, 0.95, 0.85, 0.8, 1.15, 0.95, 0.42, 0.8]
const MIX: Array[float] = [0.27, 0.27, 0.19, 0.09, 0.055, 0.035, 0.006, 0.004, 0.07, 0.01]
const SPEED: Array[float] = [19.0, 14.0, 12.5, 11.5, 10.5, 9.5, 9.0, 4.0, 3.5]      # by road class
const WEIGHT: Array[float] = [3.2, 3.0, 2.6, 2.2, 1.4, 0.8, 0.5, 0.05, 0.0]
const TIERS := 4                                   ## detailed, light textured, far, simple shape that casts the shadow of the first two
const DETAILED := BUS                              ## kinds up to this one have textured models

var world: World; var net: RoadNetwork
var target := 480
var alive := 0
var edge := PackedInt32Array(); var dir := PackedInt32Array(); var lane := PackedInt32Array(); var kind := PackedInt32Array(); var paint := PackedInt32Array()
var s := PackedFloat32Array(); var v := PackedFloat32Array(); var s0 := PackedFloat32Array(); var curve := PackedFloat32Array(); var dwell := PackedFloat32Array(); var side := PackedFloat32Array(); var brake := PackedByteArray(); var used := PackedByteArray()
var next := PackedInt32Array(); var next_lane := PackedInt32Array(); var served := PackedInt32Array(); var acted := PackedFloat32Array(); var hold := PackedFloat32Array()
var p0 := PackedVector3Array(); var p1 := PackedVector3Array(); var pos := PackedVector3Array(); var yaw := PackedFloat32Array()
var queues: Dictionary = {}                   ## lane key -> Array[int], front vehicle first
var claims: Dictionary = {}                   ## unsignalled junction -> vehicle that has waited longest and goes next
var in_node: Dictionary = {}                  ## junction -> Array[int] of vehicles currently crossing it
var pool: Array[int] = []
var mms: Array = []
var hero := 40.0                              ## radius of the fully detailed vehicles
var light := 180.0                            ## radius of the light textured ones
var spawn_edges: PackedInt32Array; var spawn_acc: PackedFloat32Array
var _spawn_centre := Vector3.INF; var _spawn_r := 0.0; var _dt := 0.033
var drawn := 0                               ## vehicles handed to the renderer in the last frame
var stopped := 0; var completed_turns := 0

func setup(w: World) -> void:
	world = w; net = w.net
	for k in MODEL.size():
		var row := []
		for lod in TIERS:
			var tex := k <= DETAILED and lod < 2; var n := MODEL[k] + ("_h%d" % lod if tex else ("_l" if k <= VAN else ""))
			if k > DETAILED and lod != 2: row.append(null); continue
			var mm := CityMaterials.instances(w.streamer.model(n)); mm.custom_aabb = AABB(Vector3(-5000, -50, -5000), Vector3(10000, 400, 10000))
			var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.material_override = w.mats.hero(MODEL[k]) if tex else w.mats.prop; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if lod == 3 else (GeometryInstance3D.SHADOW_CASTING_SETTING_ON if k > DETAILED else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF); mi.ignore_occlusion_culling = true; add_child(mi); row.append(mm)
		mms.append(row)

func apply(q: Dictionary) -> void:
	target = q.vehicles; hero = q.hero; light = q.hero * 4.5
	if edge.size() < target: _grow(target)
	for row in mms:
		for mm in row: if mm and mm.instance_count < edge.size(): mm.instance_count = edge.size()

func _grow(n: int) -> void:
	for i in range(edge.size(), n): pool.append(i)
	for arr in [edge, dir, lane, kind, paint, s, v, s0, curve, dwell, side, brake, used, next, next_lane, served, acted, hold, p0, p1, pos, yaw]: arr.resize(n)

func key(e: int, d: int, l: int) -> int: return e * 16 + d * 8 + l

# ---- spawning ---------------------------------------------------------------------------
func _plan_spawn() -> void:
	if _spawn_centre.distance_to(world.focus) < world.focus_radius * 0.18 and absf(_spawn_r - world.focus_radius) < world.focus_radius * 0.15: return
	_spawn_centre = world.focus; _spawn_r = world.focus_radius; spawn_edges = PackedInt32Array(); spawn_acc = PackedFloat32Array(); var acc := 0.0; var c := Vector2(world.focus.x, world.focus.z)
	for e in net.edges_near(c, _spawn_r):
		var q := net.pts[e]; var m := q[q.size() / 2]; var w := WEIGHT[net.cls[e]]
		if w <= 0.0 or net.length[e] < 9.0 or Vector2(m.x, m.z).distance_to(c) > _spawn_r: continue
		acc += w * minf(net.length[e], 300.0) * (net.n0[e] + net.n1[e]); spawn_edges.append(e); spawn_acc.append(acc)

func prefill() -> void:
	_plan_spawn()
	for i in target * 3:
		if alive >= target: break
		_spawn(true)

func _spawn(anywhere: bool) -> bool:
	if pool.is_empty() or spawn_edges.is_empty(): return false
	var k := spawn_acc.bsearch(randf() * spawn_acc[-1]); k = mini(k, spawn_edges.size() - 1); var e := spawn_edges[k]; var d := 0
	if net.n0[e] == 0: d = 1
	elif net.n1[e] > 0: d = randi() & 1
	var lo := net.trim_start(e, d) + 3.0; var hi := net.length[e] - net.trim_end(e, d) - 16.0          # not on top of the stop line
	if hi <= lo: return false
	var at := randf_range(lo, hi); var r := randf(); var t := 0
	while t < MIX.size() - 1 and r > MIX[t]: r -= MIX[t]; t += 1
	if t == TRUCK and net.cls[e] > 6 or t == CYCLIST and net.cls[e] < 3 or net.elevated[e] and t in [BUS, CYCLIST, TRUCK, MIXER]: t = TAXI
	var l := 7 if t == CYCLIST else randi() % net.lanes(e, d); var q: Array = queues.get_or_add(key(e, d, l), [])
	var at_i := q.size()
	for i in q.size():
		var o: int = q[i]; var gap := absf(s[o] - at)
		if gap < (LEN[kind[o]] + LEN[t]) * 0.5 + 3.0: return false
		if s[o] < at and at_i == q.size(): at_i = i
	var p := net.pose(e, d, at, _offset(e, d, l))
	if not anywhere and world.camera.global_position.distance_to(p) < (110.0 if world.rush > 0.0 else minf(_spawn_r * 0.45, 420.0)) and world.camera.is_position_in_frustum(p): return false       # never pop in beside the viewer
	var i: int = pool.pop_back(); q.insert(at_i, i); used[i] = 1; alive += 1
	edge[i] = e; dir[i] = d; lane[i] = l; kind[i] = t; s[i] = at; s0[i] = -1.0; curve[i] = 0.0; v[i] = SPEED[net.cls[e]] * 0.5; dwell[i] = 0.0; side[i] = 0.0; served[i] = -1; acted[i] = randf_range(5, 60); pos[i] = p; yaw[i] = atan2(-net.fwd.x, -net.fwd.z)
	paint[i] = 0 if t == TAXI else 1 + randi() % 11; _choose(i); return true

func _offset(e: int, d: int, l: int) -> float:
	if l < 7: return net.lane_offset(e, d, l)
	var n := net.lanes(e, d); var g := 1 if d == 0 else -1           # cyclists keep to the right-hand edge of the travel lanes
	return net.lane_offset(e, d, n - 1) + g * (net.lane_w[e] * 0.5 - 0.35)

func _choose(i: int) -> void:
	var e := edge[i]; var d := dir[i]; var n := net.end_node(e, d); var L := net.length[e]; net.pose(e, d, L, 0.0); var f := net.fwd; var best := -1; var tot := 0.0; var turn := 0.0
	for o in net.out[n]:
		var oe := o >> 1; var od := o & 1
		if oe == e or net.cls[oe] == RoadNetwork.SERVICE and net.cls[e] != RoadNetwork.SERVICE: continue
		if kind[i] == CYCLIST and net.elevated[oe]: continue
		net.pose(oe, od, 0.0, 0.0); var dt := f.x * net.fwd.x + f.z * net.fwd.z; var cr := f.x * net.fwd.z - f.z * net.fwd.x
		if dt < -0.75: continue
		var w := (0.35 + 2.4 * maxf(0.0, dt)) * (WEIGHT[net.cls[oe]] + 0.1)
		if net.nodes[net.end_node(oe, od)].distance_to(Vector2(world.focus.x, world.focus.z)) > world.focus_radius: w *= 0.35
		tot += w
		if randf() * tot < w: best = o; turn = cr
	next[i] = best
	if best >= 0:
		if lane[i] == 7: next_lane[i] = 7
		else:
			var m := net.lanes(best >> 1, best & 1); var cur := float(lane[i] + 0.5) / maxi(1, net.lanes(e, d)); next_lane[i] = m - 1 if turn > 0.5 else (0 if turn < -0.5 else clampi(int(cur * m), 0, m - 1))

func _release(i: int, q: Array) -> void:
	q.erase(i); used[i] = 0; pool.append(i); alive -= 1

# ---- simulation -------------------------------------------------------------------------
func step(dt: float) -> void:
	_dt = dt
	_plan_spawn()
	if alive < target:
		for k in (40 if world.rush > 0.0 else 6): _spawn(false)
	stopped = 0; var empty: Array[int] = []; var R := world.focus_radius * 1.25; var fx := world.focus.x; var fz := world.focus.z
	for lk: int in queues.keys():
		var q: Array = queues[lk]
		if q.is_empty(): empty.append(lk); continue
		var e := lk >> 4; var d := (lk >> 3) & 1; var L := net.length[e]; var end := L - net.trim_end(e, d); var node := net.end_node(e, d); var junction := net.node_junction[node] == 1
		var vlim := SPEED[net.cls[e]]; var lead := 1.0e9; var lead_v := 0.0; var idx := 0
		while idx < q.size():
			var i: int = q[idx]; var t := kind[i]; var half := LEN[t] * 0.5; var gap := lead - s[i] - half; var gv := lead_v
			if dwell[i] > 0.0:
				dwell[i] -= dt; gap = minf(gap, 0.3); gv = 0.0
			else: _stops(i, e, d, t)
			var line := end - (4.6 if junction else 0.0); var go := true
			if idx == 0:
				var left := line - s[i] - half
				if left < v[i] * v[i] / 5.0 + 9.0 and s[i] >= 0.0:
					go = _may_enter(i, e, d, node, junction, left)
					if not go and left < gap: gap = maxf(left, 0.0); gv = 0.0
			# Intelligent Driver Model
			var v0 := vlim * VMAX[t] * (0.55 if s[i] < s0[i] else 1.0); var vv := v[i]; var g := maxf(gap - 1.6, 0.05); var want := maxf(0.0, vv * 1.15 + vv * (vv - gv) / (2.0 * sqrt(ACC[t] * 2.6)))
			var acc := ACC[t] * (1.0 - pow(vv / v0, 4.0) - (want / g) * (want / g)) if gap < 120.0 else ACC[t] * (1.0 - pow(vv / v0, 4.0))
			if gap < 1.7: acc = -7.0
			vv = clampf(vv + clampf(acc, -7.5, 3.0) * dt, 0.0, 24.0); brake[i] = 1 if acc < -0.7 or vv < 0.3 else 0; v[i] = vv; s[i] += vv * dt
			if vv < 0.3: stopped += 1
			if lead < 1.0e8 and s[i] > lead - half - 0.4: s[i] = lead - half - 0.4            # hard no-overlap guarantee
			if s0[i] > -0.5 and s[i] >= s0[i]: s0[i] = -1.0; _leave_node(i)
			_place(i, e, d)
			lead = s[i] - half; lead_v = vv
			if idx == 0 and s[i] >= end and s0[i] < 0.0:
				if go and next[i] >= 0 and absf(pos[i].x - fx) + absf(pos[i].z - fz) < R * 1.9: _advance(i, q, e, d, node, junction); lead = 1.0e9; continue
				elif next[i] < 0 or absf(pos[i].x - fx) + absf(pos[i].z - fz) >= R * 1.9: _release(i, q); lead = 1.0e9; continue
			elif world.rush > 0.0 and s0[i] < 0.0 and absf(pos[i].x - fx) + absf(pos[i].z - fz) > R * 1.3: _release(i, q); continue          # left behind by a fast flight
			elif alive > target and idx == q.size() - 1 and s0[i] < 0.0 and world.camera.global_position.distance_to(pos[i]) > 350.0: _release(i, q); continue
			idx += 1
	for k in empty: if queues[k].is_empty(): queues.erase(k)          # somebody may have turned into it during this step
	_draw()

func _stops(i: int, e: int, d: int, t: int) -> void:
	if t == BUS:
		if served[i] != e and lane[i] == net.lanes(e, d) - 1 and net.bus_stops.has(e):
			for b: float in net.bus_stops[e]:
				var at := b if d == 0 else net.length[e] - b
				if absf(s[i] - at) < 1.2 + v[i] * 0.1: dwell[i] = randf_range(6, 11); served[i] = e; world.audio.event("busair", pos[i], 90.0)
				elif at > s[i] and at - s[i] < v[i] * v[i] / 2.5 + 3.0: v[i] = maxf(1.0, v[i] - 0.09)
	elif t == TAXI:                                       # taxis pull towards the kerb for a fare
		acted[i] -= _dt
		if acted[i] < 0.0 and net.cls[e] > 2 and lane[i] == net.lanes(e, d) - 1 and s[i] > 18.0 and s[i] < net.length[e] - 30.0: dwell[i] = randf_range(4, 9); acted[i] = randf_range(40, 120)
	var w := 0.85 if dwell[i] > 0.0 and t == TAXI else 0.0; side[i] = lerpf(side[i], w, 0.05)

func _may_enter(i: int, e: int, d: int, node: int, junction: bool, left: float) -> bool:
	var o := next[i]
	if o < 0: return true
	var g := net.node_signal[node]
	if g >= 0 and junction and left > -2.5 and not net.internal_link(e, d):               # past the line already: clear the junction
		var st := net.signal_state(g, net.ph1[e] if d == 0 else net.ph0[e], world.time)
		if st == 0 or st == 1 and left > v[i] * 1.1: return false
	var oe := o >> 1; var od := o & 1; var q: Array = queues.get(key(oe, od, next_lane[i]), [])
	if not q.is_empty():                                  # keep the box clear: wait until there is room on the far side
		var last: int = q[-1]
		var start := net.trim_start(oe, od); var back := s[last] - LEN[kind[last]] * 0.5
		if back - start < LEN[kind[i]] + 2.0 and v[last] < 3.5: _unclaim(node, i); return false
		if s[last] < start + 4.0 and back < start - pos[i].distance_to(net.pose(oe, od, start, 0.0)) * 0.9 + LEN[kind[i]] * 0.5 + 1.0: return false      # merging behind a vehicle that is still turning in
	if junction:
		var c: Array = in_node.get(node, [])
		if g < 0 and claims.has(node) and claims[node] != i:
			var w: int = claims[node]
			if used[w] and net.end_node(edge[w], dir[w]) == node: return false
			claims.erase(node)
		for other: int in c:
			if other == i or not used[other] or edge[other] == e: continue
			if g < 0 and served_from(other) != e:
				hold[i] += _dt
				if hold[i] > 5.0: claims[node] = i
				return false
			if g >= 0 and curve[other] > 0.0 and pos[other].distance_squared_to(net.pose(e, d, net.length[e], 0.0)) < 36.0 and served_from(other) != e: return false
	return true

var _from: Dictionary = {}
func served_from(i: int) -> int: return _from.get(i, -1)

func _unclaim(node: int, i: int) -> void:
	hold[i] = 0.0
	if claims.get(node, -1) == i: claims.erase(node)

func _advance(i: int, q: Array, e: int, d: int, node: int, junction: bool) -> void:
	_unclaim(node, i); q.pop_front(); var o := next[i]; var oe := o >> 1; var od := o & 1; var l := next_lane[i]; var start := net.trim_start(oe, od)
	var a := pos[i]; var fa := Vector3(-sin(yaw[i]), 0, -cos(yaw[i])); var b := net.pose(oe, od, start, _offset(oe, od, l)); var chord := a.distance_to(b)
	var ang := absf(fa.signed_angle_to(net.fwd, Vector3.UP)); var c := maxf(0.4, chord * (1.0 + ang * ang * 0.045))
	p0[i] = a; curve[i] = c; var fb := net.fwd; var cr := fa.x * fb.z - fa.z * fb.x; var k := chord * 0.5
	if absf(cr) > 0.15: k = clampf(((b.x - a.x) * fb.z - (b.z - a.z) * fb.x) / cr, chord * 0.15, chord * 1.2)
	p1[i] = a + fa * k; edge[i] = oe; dir[i] = od; lane[i] = l; s[i] = start - c; s0[i] = start
	queues.get_or_add(key(oe, od, l), []).append(i); _from[i] = e; completed_turns += 1
	if junction: in_node.get_or_add(node, []).append(i)
	_choose(i)

func _leave_node(i: int) -> void:
	for n in [net.a[edge[i]], net.b[edge[i]]]: if in_node.has(n): in_node[n].erase(i); if in_node[n].is_empty(): in_node.erase(n)

func _place(i: int, e: int, d: int) -> void:
	var off := _offset(e, d, lane[i]) + side[i] * (1 if d == 0 else -1)
	if s[i] < s0[i]:
		var u := clampf(1.0 - (s0[i] - s[i]) / curve[i], 0.0, 1.0); var b := net.pose(e, d, s0[i], off); var m := p0[i].lerp(p1[i], u); var n := p1[i].lerp(b, u); pos[i] = m.lerp(n, u); var f := n - m
		if f.length_squared() > 0.0001: yaw[i] = lerp_angle(yaw[i], atan2(-f.x, -f.z), 0.5)
	else:
		pos[i] = net.pose(e, d, s[i], off); yaw[i] = lerp_angle(yaw[i], atan2(-net.fwd.x, -net.fwd.z), 0.22)

func _draw() -> void:
	var cam := world.camera.global_position; var fwd := -world.camera.global_basis.z; var bufs: Array[PackedFloat32Array] = []; var cnt := PackedInt32Array(); cnt.resize(MODEL.size() * TIERS)
	for k in MODEL.size() * TIERS: bufs.append(PackedFloat32Array())
	for i in edge.size():
		if not used[i]: continue
		var p := pos[i]; var to := p - cam; var d2 := to.length_squared()
		if d2 > 900.0 and to.dot(fwd) < 0.25 * sqrt(d2): continue            # well outside the view
		var k := kind[i] * TIERS + (2 if kind[i] > DETAILED or d2 > light * light else (1 if d2 > hero * hero else 0))
		var c := cos(yaw[i]); var q := sin(yaw[i]); cnt[k] += 1
		bufs[k].append_array([c, 0.0, q, p.x, 0.0, 1.0, 0.0, p.y, -q, 0.0, c, p.z, 1.0, 1.0, 1.0, 1.0, float(paint[i]), float((paint[i] * 7 + i) % 24), float(brake[i]), 0.0])
	for k in range(3, (DETAILED + 1) * TIERS, TIERS): bufs[k].append_array(bufs[k - 3]); bufs[k].append_array(bufs[k - 2]); cnt[k] = cnt[k - 3] + cnt[k - 2]
	drawn = 0
	for k in MODEL.size() * TIERS: if k % TIERS < 3: drawn += bufs[k].size() / 20
	for k in MODEL.size() * TIERS:
		var mm: MultiMesh = mms[k / TIERS][k % TIERS]
		if mm == null: continue
		if bufs[k].size() != cnt[k] * 20: push_error("vehicle buffer out of step")
		mm.visible_instance_count = cnt[k]
		if cnt[k] == 0: continue
		var b: PackedFloat32Array = bufs[k]; b.resize(mm.instance_count * 20); mm.buffer = b
