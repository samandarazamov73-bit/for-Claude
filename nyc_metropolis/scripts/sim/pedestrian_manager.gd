class_name PedestrianManager
extends Node3D
## People walk the real sidewalk graph. The CPU only acts when somebody reaches the end of a leg (a corner, a kerb, a door);
## in between, the vertex shader moves and animates them. That keeps well over a thousand people affordable on an M1.
## Every sidewalk is a strip with its own clear width: trees, lamps, benches and bus shelters stand outside it. People keep to the
## right half of the strip; near the viewer they also look ahead, follow, overtake, step aside and queue at the kerb.

enum Mode {WALK, WAIT, LEAVE, QUEUE}
const TICK := 0.2
const MAX_LEG := 55.0
const NEAR := 120.0
const AWARE := 150.0                          ## people this close to the viewer avoid one another
const BODY := 0.52                            ## shoulder room
const PEOPLE: Array[String] = ["man", "woman", "suit", "girl"]
var world: World; var net: RoadNetwork
var target := 800; var alive := 0; var waiting := 0; var crossing := 0; var crossed_on_red := 0
var edge := PackedInt32Array(); var back := PackedByteArray(); var leg := PackedInt32Array(); var mode := PackedByteArray(); var look := PackedInt32Array(); var used := PackedByteArray(); var dog := PackedByteArray()
var speed := PackedFloat32Array(); var start := PackedFloat32Array(); var dur := PackedFloat32Array(); var lateral := PackedFloat32Array(); var yaw := PackedFloat32Array(); var cur := PackedFloat32Array(); var phase := PackedFloat32Array(); var from := PackedVector3Array(); var to := PackedVector3Array()
var mms: Array[MultiMesh] = []; var hero := 25.0; var _stride: Array = []; var _clock := 0.0; var _now := 0.0
var _edges := PackedInt32Array(); var _acc := PackedFloat32Array(); var _centre := Vector3.INF; var _r := 0.0; 
var pace := PackedFloat32Array(); var spot := PackedInt32Array(); var _spots: Dictionary = {}; var _grid: Dictionary = {}          ## preferred speed; place in the group waiting at a kerb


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
		for a in [edge, back, leg, mode, look, used, dog, spot, pace, speed, start, dur, lateral, yaw, cur, phase, from, to]: a.resize(target)
		for m in mms: m.instance_count = target

func _path(e: int) -> PackedVector2Array: return net.ped_edges[e][5]

func _plan() -> void:
	var r := minf(world.focus_radius * 0.55, 900.0)
	if _centre.distance_to(world.focus) < r * 0.15 and absf(_r - r) < r * 0.15: return
	_centre = world.focus; _r = r; _edges.clear(); _acc.clear(); var t := 0.0; var c := Vector2(_centre.x, _centre.z)
	for e in net.edges_near(c, r, true):
		var n: Vector2 = net.ped_nodes[net.ped_edges[e][0]]; var m: Vector2 = net.ped_nodes[net.ped_edges[e][1]]
		if net.ped_edges[e][2] == 1 or minf(n.distance_to(c), m.distance_to(c)) > r: continue
		var w: PackedVector2Array = net.ped_edges[e][6]
		t += n.distance_to(m) * (1.3 if net.ped_edges[e][2] == 2 else 1.0) * clampf(w[w.size() / 2].length(), 0.25, 1.5); _edges.append(e); _acc.append(t)

func prefill() -> void:
	_plan(); _now = world.time
	_spots.clear(); waiting = 0
	for i in edge.size(): if not used[i]: _spawn(i, true)
	_draw()

func _spawn(i: int, anywhere: bool) -> void:
	if _edges.is_empty(): return
	var e := _edges[mini(_acc.bsearch(randf() * _acc[-1]), _edges.size() - 1)]; var q := _path(e); var b := randi() & 1
	var park: bool = net.ped_edges[e][2] == 2; var jog := park and randf() < 0.16; var at := randf(); var tot := 0.0; var k := 0
	for j in q.size() - 1: tot += q[j].distance_to(q[j + 1])
	at *= tot
	while k < q.size() - 2 and at > q[k].distance_to(q[k + 1]): at -= q[k].distance_to(q[k + 1]); k += 1       # evenly along the strip, not once per vertex
	if not used[i]: alive += 1
	used[i] = 1; edge[i] = e; back[i] = b; leg[i] = k; look[i] = randi() % 1024; pace[i] = randf_range(2.5, 3.3) if jog else clampf(randfn(1.35, 0.20), 0.85, 1.9); speed[i] = pace[i]; dog[i] = 1 if (not jog and randf() < (0.10 if park else 0.02)) else 0; spot[i] = -1
	lateral[i] = randf_range(0.18, 0.90); mode[i] = Mode.WALK; cur[i] = 0.0; var f := at / maxf(0.01, q[k].distance_to(q[k + 1])); var A := _at(e, b, k, f, lateral[i])
	if not anywhere:
		if world.camera.global_position.distance_to(A) < 45.0 and world.camera.is_position_in_frustum(A): used[i] = 0; alive -= 1; return
		if not park and randf() < 0.4:                            # step out of a doorway instead of appearing on the pavement
			var w := _house(A, q[k + 1] - q[k])
			if w != Vector3.ZERO: _leg(i, A + w, A, _now); cur[i] = 1.0; return
	_leg(i, A, _goal(i), _now)

## Point on a strip: fraction f of segment k, lateral u (1 = right edge as seen in the direction of travel).
func _at(e: int, b: int, k: int, f: float, u: float) -> Vector3:
	var q: PackedVector2Array = net.ped_edges[e][5]; var w: PackedVector2Array = net.ped_edges[e][6]; var p := q[k].lerp(q[k + 1], f) + w[k].lerp(w[k + 1], f) * (u if b == 0 else -u)
	return Vector3(p.x, 2.62 if net.ped_edges[e][2] == 1 else 2.75, p.y)

func _goal(i: int) -> Vector3: return _at(edge[i], back[i], leg[i], 1.0 if back[i] == 0 else 0.0, lateral[i])

func _leg(i: int, a: Vector3, b: Vector3, t: float) -> void:
	from[i] = a; to[i] = b; var l := a.distance_to(b); dur[i] = maxf(0.05, l / speed[i]); start[i] = t
	if l > 0.05: yaw[i] = atan2(a.x - b.x, a.z - b.z)

## Way to the nearest facade across the pavement, or zero where there is none.
func _house(p: Vector3, d: Vector2) -> Vector3:
	d = d.normalized(); var best := Vector3.ZERO
	for sd: float in [1.0, -1.0]:
		for r: float in [1.5, 2.5, 3.5, 4.5, 5.5]:
			var s := Vector3(-d.y, 0, d.x) * sd * r
			if world.data.height(p.x + s.x, p.z + s.z) > 6.0: if best == Vector3.ZERO or r < best.length(): best = s
			if best != Vector3.ZERO: break
	return best

func _arrive(i: int, t: float) -> void:
	if mode[i] != Mode.WAIT: phase[i] = fposmod(phase[i] + speed[i] * dur[i] / float(_stride[look[i] & 3][1 if speed[i] > 2.3 else 0]), 1.0)      # the feet carry on where the last leg ended
	if mode[i] == Mode.LEAVE: used[i] = 0; alive -= 1; return
	if mode[i] == Mode.WAIT or mode[i] == Mode.QUEUE:
		if _can_cross(edge[i]):
			if mode[i] == Mode.WAIT: waiting -= 1
			_spots.erase(spot[i]); spot[i] = -1; mode[i] = Mode.WALK; crossing += 1; cur[i] = 0.0; _leg(i, to[i], _goal(i), _now)
		else:
			if mode[i] == Mode.QUEUE: mode[i] = Mode.WAIT; waiting += 1; from[i] = to[i]; var g := _path(edge[i]); var dd := (g[1] - g[0]) * (1 if back[i] == 0 else -1); yaw[i] = atan2(-dd.x, -dd.y)
			start[i] = _now; dur[i] = 0.3
		return
	if cur[i] > 0.5: cur[i] = 0.0; _leg(i, to[i], _goal(i), t); return          # back on course after a step aside, or out of the door
	var q := _path(edge[i]); var last := leg[i] == q.size() - 2 if back[i] == 0 else leg[i] == 0
	if not last: leg[i] += 1 if back[i] == 0 else -1; _leg(i, to[i], _goal(i), t); return
	var kind: int = net.ped_edges[edge[i]][2]
	if to[i].distance_to(_centre) > _r * 1.3: used[i] = 0; alive -= 1; return
	if kind == 0 and randf() < 0.07:                             # go indoors
		var h := _house(to[i], q[1] - q[0])
		if h != Vector3.ZERO: mode[i] = Mode.LEAVE; _leg(i, to[i], to[i] + h, t); return
	var node: int = net.ped_edges[edge[i]][1 - back[i]]; var opts := net.ped_adj[node]; var pick := -1; var tot := 0.0
	for o in opts:
		if o == edge[i]: continue
		var w := 1.0 if net.ped_edges[o][2] != 1 else 0.55
		tot += w
		if randf() * tot < w: pick = o
	if pick < 0: back[i] = 1 - back[i]; _leg(i, to[i], _goal(i), t); return
	var was := Vector3i(edge[i], back[i], leg[i]); edge[i] = pick; back[i] = 0 if net.ped_edges[pick][0] == node else 1; leg[i] = 0 if back[i] == 0 else _path(pick).size() - 2
	if net.ped_edges[pick][2] == 1:
		if not _can_cross(pick):
			if not _queue_up(i, pick, t): edge[i] = was.x; back[i] = 1 - was.y; leg[i] = was.z; _leg(i, to[i], _goal(i), t)          # no room at this corner: turn back
			return
		crossing += 1
	_leg(i, to[i], _goal(i), t)

## A free place in the group waiting at the kerb: on the right half of the crossing, so that people coming off it get past, and
## clear of the group that waits at the same corner for the other street. False when the corner is full.
func _queue_up(i: int, e: int, t: float) -> bool:
	var q := _path(e); var b := back[i]; var a := q[0] if b == 0 else q[1]; var d := ((q[1] - q[0]) * (1 if b == 0 else -1)).normalized(); var n := Vector2(-d.y, d.x); var best := 1.0e9; var p := Vector2.ZERO; var me := Vector2(to[i].x, to[i].z); var others: Array[Vector2] = []; var key := -1; var side := 0.0
	for o: Vector2 in _spots.values(): if o.distance_squared_to(a) < 36.0: others.append(o)
	for k in 20:
		var off := 0.2 + 0.62 * (k % 5); var g := a + n * off - d * (0.1 + 0.7 * (k / 5)); var c := me.distance_to(g) + 0.5 * (k / 5)
		if c >= best or _spots.has((e * 2 + b) * 32 + k): continue
		var free := true
		for o in others: if o.distance_squared_to(g) < 0.3: free = false; break
		if free: best = c; key = (e * 2 + b) * 32 + k; p = g; side = off
	if key < 0: return false
	var w: PackedVector2Array = net.ped_edges[e][6]
	spot[i] = key; _spots[key] = p; mode[i] = Mode.QUEUE; lateral[i] = clampf(side / maxf(0.5, w[0].length()), 0.1, 0.92); _leg(i, to[i], Vector3(p.x, 2.75, p.y), t); return true

## Everybody near the viewer looks two metres ahead.
func _look_out() -> void:
	var cam := world.camera.global_position; _grid.clear(); var near := PackedInt32Array(); var pos := PackedVector2Array(); var head := PackedVector2Array(); var slot := {}
	for i in edge.size():
		if not used[i] or absf(from[i].x - cam.x) > AWARE or absf(from[i].z - cam.z) > AWARE or cam.y > AWARE: continue
		var p := position_of(i); slot[i] = near.size(); near.append(i); pos.append(Vector2(p.x, p.z)); head.append(Vector2(-sin(yaw[i]), -cos(yaw[i])))
		_grid.get_or_add(Vector2i(floori(p.x * 0.5), floori(p.z * 0.5)), []).append(near.size() - 1)
	for a in near.size():
		var i := near[a]
		if mode[i] != Mode.WALK and mode[i] != Mode.QUEUE: continue
		var p := pos[a]; var d := head[a]; var c := Vector2i(floori(p.x * 0.5), floori(p.y * 0.5)); var want := pace[i]; var aside := 0.0; var close := 1.0e9
		for x in range(-1, 2):
			for y in range(-1, 2):
				for o: int in _grid.get(c + Vector2i(x, y), []):
					if o == a: continue
					var r := pos[o] - p; var ahead := r.dot(d); var j := near[o]
					if ahead < -0.15 or ahead > 2.1 or ahead < 0.25 and i < j and mode[j] == Mode.WALK: continue
					var lat := -r.x * d.y + r.y * d.x; if absf(lat) > BODY or ahead > close: continue      # positive = to the right
					close = ahead; var c2 := d.dot(head[o]) if mode[j] == Mode.WALK else 0.0
					if c2 > 0.5: want = minf(want, maxf(0.35, speed[j] * (0.92 if ahead < 1.1 else 1.0))) if speed[j] < pace[i] + 0.05 else want
					elif mode[j] != Mode.WALK and ahead < 0.9: want = minf(want, 0.7)
					elif ahead < 0.8 and (c2 > -0.5 or i > j): want = minf(want, 0.4)
					aside = (absf(lat) - BODY - 0.08) * (1.0 if lat >= 0.0 else -1.0)
		if mode[i] == Mode.WALK and (cur[i] < 0.5 or _now - start[i] > 0.5) and aside != 0.0 and (start[i] + dur[i] - _now) * speed[i] > 0.9:
			var w: PackedVector2Array = net.ped_edges[edge[i]][6]; var hw := maxf(0.1, w[leg[i]].lerp(w[leg[i] + 1], 0.5).length()); var u := clampf(lateral[i] + aside / hw, -0.1, 0.95)
			if absf(u - lateral[i]) * hw > 0.08:
				var st := minf(1.5, (start[i] + dur[i] - _now) * speed[i] * 0.7); var n := Vector2(-d.y, d.x) * (u - lateral[i]) * hw; lateral[i] = u; _retime(i, want); _leg(i, Vector3(p.x, from[i].y, p.y), Vector3(p.x + d.x * st + n.x, from[i].y, p.y + d.y * st + n.y), _now); cur[i] = 1.0; continue
		if absf(want - speed[i]) > 0.06: var e := to[i]; _retime(i, want); _leg(i, Vector3(p.x, from[i].y, p.y), e, _now)

## Changes speed in mid-stride: the walk cycle continues from where it is.
func _retime(i: int, v: float) -> void:
	phase[i] = fposmod(phase[i] + speed[i] * clampf(_now - start[i], 0.0, dur[i]) / float(_stride[look[i] & 3][1 if speed[i] > 2.3 else 0]), 1.0); speed[i] = v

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
		if world.rush > 0.0 and from[i].distance_squared_to(_centre) > _r * _r * 2.0:          # left behind by a fast flight
			if mode[i] == Mode.WAIT: waiting -= 1
			_spots.erase(spot[i]); spot[i] = -1; used[i] = 0; alive -= 1; _spawn(i, false); continue
		if left > 2000.0: start[i] -= World.TIME_WRAP; left -= World.TIME_WRAP
		if left <= 0.0: _arrive(i, start[i] + dur[i])
	_look_out(); _draw()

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
