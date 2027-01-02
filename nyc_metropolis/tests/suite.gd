extends SceneTree
## Behaviour checks on the real district data: the managers are stepped with a fixed time step, no window needed.

const DT := 1.0 / 30.0
var w: World
var failed := 0

func _initialize() -> void: _run.call_deferred()

func check(ok: bool, text: String) -> void:
	print(("PASS " if ok else "FAIL ") + text)
	if not ok: failed += 1

func _run() -> void:
	seed(7); var suite := OS.get_cmdline_user_args()[0]
	w = load("res://scenes/main.tscn").instantiate(); root.add_child(w); await process_frame; w.set_process(false); w.quality.auto = false
	await call("_" + suite)
	print("SUITE %s %s" % [suite, "ok" if failed == 0 else "failed"]); quit(1 if failed else 0)

func _view(p: Vector3, yaw: float, pitch: float) -> void:
	w.camera.jump(p, yaw, pitch, 50.0); w._update_focus()

func _tick() -> void:
	w.time = fmod(w.time + DT, World.TIME_WRAP)

func _obb_hit(t: TrafficManager, i: int, j: int) -> bool:
	var d := t.pos[j] - t.pos[i]
	if absf(d.y) > 2.0: return false
	var ax := [Vector2(-sin(t.yaw[i]), -cos(t.yaw[i])), Vector2(-sin(t.yaw[j]), -cos(t.yaw[j]))]; var e := Vector2(d.x, d.z); var hl := [t.LEN[t.kind[i]] * 0.5 - 0.2, t.LEN[t.kind[j]] * 0.5 - 0.2]; var hw := [_hw(t, i), _hw(t, j)]
	for a in 2:
		for b in 2:
			var n: Vector2 = ax[a] if b == 0 else ax[a].orthogonal(); var r := 0.0
			for k in 2: r += hl[k] * absf(ax[k].dot(n)) + hw[k] * absf(ax[k].orthogonal().dot(n))
			if absf(e.dot(n)) > r: return false
	return true
func _hw(t: TrafficManager, i: int) -> float: return 0.25 if t.kind[i] == t.CYCLIST else (1.1 if t.kind[i] >= t.TRUCK else 0.85)

func _traffic() -> void:
	var t := w.traffic; var net := w.net; _view(Vector3(300, 420, 500), 12.0, -35.0); t.prefill()
	check(t.alive == t.target, "vehicle population fills to its target (%d / %d)" % [t.alive, t.target])
	_tick(); t.step(DT); var c0 := w.camera.global_position; var f0 := -w.camera.global_basis.z; var want := 0
	for i in t.edge.size(): if t.used[i] and (t.pos[i].distance_to(c0) <= 30.0 or (t.pos[i] - c0).dot(f0) >= 0.25 * t.pos[i].distance_to(c0)): want += 1
	check(want > 50 and t.drawn == want, "every vehicle in view reaches the renderer (%d of %d)" % [t.drawn, want])
	var lane_overlap := 0; var red := 0; var entries := 0; var inside := 0; var pairs := 0; var kinds := {}; var es := {}; var samples := 0; var seen := 0; var still := PackedFloat32Array(); still.resize(t.edge.size()); var worst_still := 0.0; var moved := 0.0; var worst_at := ""; var lo := 9999; var hi := 0; var t0 := Time.get_ticks_usec(); var spent := 0
	var n_steps := 30 * 200
	for k in n_steps:
		var e0 := t.edge.duplicate(); var d0 := t.dir.duplicate(); var u0 := t.used.duplicate(); var p0 := t.s.duplicate()
		_tick(); var a := Time.get_ticks_usec(); t.step(DT); spent += Time.get_ticks_usec() - a; lo = mini(lo, t.alive); hi = maxi(hi, t.alive)
		if k == 150: lo = 9999; hi = 0          # the first seconds move the population here from the start view
		for i in t.edge.size():
			if not t.used[i] or not u0[i]: still[i] = 0.0; continue
			if t.edge[i] == e0[i] and t.s0[i] < 0.0:                       # the moment the front bumper passes the stop line
				var nd := net.end_node(e0[i], d0[i]); var g := net.node_signal[nd]; var line := net.length[e0[i]] - net.trim_end(e0[i], d0[i]) - 4.6 - t.LEN[t.kind[i]] * 0.5
				if g >= 0 and net.node_junction[nd] == 1 and not net.internal_link(e0[i], d0[i]) and p0[i] <= line and t.s[i] > line:
					entries += 1
					if net.signal_state(g, net.ph1[e0[i]] if d0[i] == 0 else net.ph0[e0[i]], w.time) == 0: red += 1
			still[i] = still[i] + DT if t.v[i] < 0.3 else 0.0
			if still[i] > worst_still: worst_still = still[i]; worst_at = "%s edge %d lane %d kind %s" % [t.pos[i].round(), t.edge[i], t.lane[i], t.MODEL[t.kind[i]]]
		if k % 15 == 0:
			for q: Array in t.queues.values():
				for j in range(1, q.size()):
					if t.s[q[j - 1]] - t.s[q[j]] < (t.LEN[t.kind[q[j]]] + t.LEN[t.kind[q[j - 1]]]) * 0.5 - 0.05: lane_overlap += 1
		if k % 60 == 0:
			samples += 1; var grid := {}
			for i in t.edge.size():
				if not t.used[i]: continue
				seen += 1; moved += t.v[i]; var p := t.pos[i]
				if not net.elevated[t.edge[i]] and w.data.height(p.x, p.z) > 6.5: inside += 1
				var c := Vector2i(floori(p.x / 14.0), floori(p.z / 14.0))
				for x in range(-1, 2):
					for y in range(-1, 2):
						for o: int in grid.get(c + Vector2i(x, y), []): if _obb_hit(t, i, o): pairs += 1; var why := "%s%s" % ["cyclist " if t.CYCLIST in [t.kind[i], t.kind[o]] else "", "side by side" if t.edge[i] == t.edge[o] and t.s0[i] < 0 and t.s0[o] < 0 and t.dir[i] == t.dir[o] else ("oncoming" if t.edge[i] == t.edge[o] and t.s0[i] < 0 and t.s0[o] < 0 else ("both turning" if t.s0[i] >= 0 and t.s0[o] >= 0 else ("turning and queued" if t.s0[i] >= 0 or t.s0[o] >= 0 else "different streets")))]; kinds[why] = kinds.get(why, 0) + 1; if why == "different streets" or why == "side by side": var ek := Vector2i(t.edge[i], t.edge[o]); es[ek] = es.get(ek, 0) + 1
				grid.get_or_add(c, []).append(i)
	check(lane_overlap == 0, "no two vehicles overlap inside a lane (%d)" % lane_overlap)
	check(entries > 200 and red <= entries * 0.01, "signals are obeyed: %d of %d stop lines crossed on red" % [red, entries])
	check(float(inside) / seen < 0.005, "vehicles stay clear of buildings: %.2f %% of samples under or inside one" % [100.0 * inside / seen])
	check(float(pairs) / seen < 0.01, "vehicle bodies overlapping across lanes or in junctions: %.2f %%" % [100.0 * pairs / seen])
	var top := es.keys(); top.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return es[a] > es[b]); print("INFO overlaps by situation: ", kinds, " ", top.slice(0, 6).map(func(e: Vector2i) -> String: return "%s x%d near %s lw %.1f" % [e, es[e], net.nodes[net.a[e.x]].round(), net.lane_w[e.x]]))
	check(worst_still < 150.0, "no permanent gridlock: longest standstill %.0f s (%s)" % [worst_still, worst_at])
	for i in t.edge.size():
		if t.used[i] and still[i] > 90.0:
			var nd := net.end_node(t.edge[i], t.dir[i]); var o := t.next[i]; print("INFO stuck %s edge %d/%d lane %d s %.1f of %.1f trims %.1f node %d signal %d next %d kerbside %.1f in junction %s far queue %s" % [t.MODEL[t.kind[i]], t.edge[i], t.dir[i], t.lane[i], t.s[i], net.length[t.edge[i]], net.trim_end(t.edge[i], t.dir[i]), nd, net.node_signal[nd], o, t.s0[i], t.in_node.get(nd, []), [] if o < 0 else t.queues.get(t.key(o >> 1, o & 1, t.next_lane[i]), []).map(func(q: int) -> String: return "%d:%s s%.1f v%.1f" % [q, t.MODEL[t.kind[q]], t.s[q], t.v[q]])])
	check(moved / seen > 2.0, "traffic flows: mean speed %.1f m/s, %d turns completed" % [moved / seen, t.completed_turns])
	check(lo > t.target * 0.9 and hi <= t.edge.size(), "population stays stable (%d to %d)" % [lo, hi])
	print("INFO traffic step %.2f ms for %d vehicles on this machine, drawing data included" % [spent / 1000.0 / n_steps, t.target])

## 1.5 m or more inside a building on every side (the height map has 2.5 m cells, so shallower contact cannot be told apart)
func _deep(q: Vector3) -> bool:
	for o in [Vector2(1.5, 0), Vector2(-1.5, 0), Vector2(0, 1.5), Vector2(0, -1.5)]: if w.data.height(q.x + o.x, q.z + o.y) < 7.0: return false
	return true

func _people() -> void:
	var t := w.traffic; var p := w.people; var net := w.net; _view(Vector3(300, 300, 300), 12.0, -40.0); t.prefill(); p.prefill()
	check(p.alive == p.target, "pedestrian population fills to its target (%d / %d)" % [p.alive, p.target])
	var bad := 0; var crossings := 0; var hit := 0; var seen := 0; var inb := 0; var lo := 9999; var jump := 0; var spent := 0; var maxwait := 0; var n_steps := 30 * 130; var last := PackedVector3Array(); last.resize(p.edge.size()); var was := p.look.duplicate(); var where := {}
	for i in p.edge.size(): last[i] = p.position_of(i)
	for k in n_steps:
		_tick(); t.step(DT); var a := Time.get_ticks_usec(); p.step(DT); spent += Time.get_ticks_usec() - a; lo = mini(lo, p.alive); maxwait = maxi(maxwait, p.waiting)
		if k % 30 != 0: continue
		p._now = w.time; var cars := {}
		for i in t.edge.size(): if t.used[i]: cars.get_or_add(Vector2i(floori(t.pos[i].x / 12.0), floori(t.pos[i].z / 12.0)), []).append(i)
		for i in p.edge.size():
			if not p.used[i]: was[i] = -1; continue
			var q := p.position_of(i); seen += 1
			if was[i] == p.look[i] and q.distance_to(last[i]) > 7.0: jump += 1
			was[i] = p.look[i]; last[i] = q; var e: Array = net.ped_edges[p.edge[i]]
			if p.mode[i] == p.Mode.WALK and e[2] == 1:
				crossings += 1
				if e[3] >= 0 and net.signal_state(e[3], e[4], w.time) != 0: bad += 1
			elif p.mode[i] == p.Mode.WALK and _deep(q) and not _deep(p.from[i]): inb += 1; where[p.edge[i]] = where.get(p.edge[i], 0) + 1
			for x in range(-1, 2):
				for y in range(-1, 2):
					for o: int in cars.get(Vector2i(floori(q.x / 12.0) + x, floori(q.z / 12.0) + y), []):
						var d := q - t.pos[o]; var f := Vector3(-sin(t.yaw[o]), 0, -cos(t.yaw[o]))
						if absf(d.y) < 2.0 and absf(d.dot(f)) < t.LEN[t.kind[o]] * 0.5 and absf(d.x * f.z - d.z * f.x) < 0.9: hit += 1
	check(crossings > 100 and bad <= crossings * 0.02, "people cross on their signal: %d of %d crossing samples against moving traffic" % [bad, crossings])
	check(maxwait > 0, "people wait at the kerb (up to %d at once)" % maxwait)
	check(float(hit) / seen < 0.002, "people and vehicles do not overlap: %.3f %% of samples" % [100.0 * hit / seen])
	check(float(inb) / seen < 0.01, "sidewalk paths clear of buildings: %.2f %% of samples inside one" % [100.0 * inb / seen])
	var top := where.keys(); top.sort_custom(func(a: int, b: int) -> bool: return where[a] > where[b]); print("INFO paths most inside buildings: ", top.slice(0, 8).map(func(e: int) -> String: return "%d@%s:%d" % [e, net.ped_nodes[net.ped_edges[e][0]].round(), where[e]]), " of ", top.size())
	check(float(jump) / seen < 0.001, "nobody teleports: %d jumps in %d samples" % [jump, seen])
	check(lo > p.target * 0.85, "population stays stable (lowest %d)" % lo)
	for v in [[Vector3(-250, 230, -700), -150.0], [Vector3(300, 150, -300), 60.0], [Vector3(700, 300, -900), 200.0]]:
		_view(v[0], v[1], -8.0)
		for i in p.edge.size(): p.used[i] = 0
		p.alive = 0; p.prefill(); check(p.alive == p.target, "streets stay populated when looking towards the horizon from %s (%d people)" % [v[0], p.alive])
	print("INFO pedestrian step %.2f ms average for %d people" % [spent / 1000.0 / n_steps, p.target])

## Solid street furniture: kind -> radius that nobody may enter.
const SOLID := {"tree": 0.20, "lamp": 0.13, "signal": 0.13, "hydrant": 0.16, "bin": 0.24, "mailbox": 0.22, "fountain": 0.2, "bench": 0.34, "bikerack": 0.5, "stander": 0.22, "vendor": 0.5, "flag": 0.1}

## Every sidewalk of the whole city, sampled each metre over its full width; then a crowd watched at close range.
func _walkways() -> void:
	var net := w.net; var grid := {}; var total := 0
	for k: String in SOLID:
		if not w.data.props.has(k): continue
		for key: Vector2i in w.data.props[k]:
			var a: PackedFloat32Array = w.data.props[k][key]
			for i in range(0, a.size(), 7): total += 1; grid.get_or_add(Vector2i(floori(a[i] / 3.0), floori(a[i + 2] / 3.0)), []).append([Vector2(a[i], a[i + 2]), SOLID[k] * (1.0 if k != "tree" else a[i + 4]), k])
	var seen := 0; var hit := {}; var road := 0; var inb := 0; var where := []
	for e: Array in net.ped_edges:
		var q: PackedVector2Array = e[5]; var wv: PackedVector2Array = e[6]
		for s in q.size() - 1:
			var n := maxi(1, int(q[s].distance_to(q[s + 1]))); for m in n:
				var f := float(m) / n
				for u in [-1.0, 0.0, 1.0]:
					var p: Vector2 = q[s].lerp(q[s + 1], f) + wv[s].lerp(wv[s + 1], f) * u; seen += 1; var c := Vector2i(floori(p.x / 3.0), floori(p.y / 3.0))
					for x in range(-1, 2):
						for y in range(-1, 2):
							for o: Array in grid.get(c + Vector2i(x, y), []): if p.distance_to(o[0]) < o[1]: hit[o[2]] = hit.get(o[2], 0) + 1; if where.size() < 6: where.append("%s %s" % [o[2], p.round()])
					if e[2] != 1 and _deep(Vector3(p.x, 0, p.y)): inb += 1
	var bad := 0
	for k in hit: bad += hit[k]
	check(net.ped_edges.size() > 8000, "the whole city has sidewalks (%d strips and crossings)" % net.ped_edges.size())
	check(bad <= seen * 0.0005, "no walking line passes through furniture, trees or people standing about: %d of %d samples against %d objects %s %s" % [bad, seen, total, hit, where])
	check(inb < seen * 0.01, "sidewalks run under buildings only at arcades and passages (%.2f %%; exact check: tools/pipeline/check.py)" % [100.0 * inb / seen])

	var kinds := {}; var p := w.people; var touch := 0; var bodies := 0; var through := 0; var slow := 0
	for v: Vector3 in [Vector3(1520, 8, -3350), Vector3(2240, 8, -5760), Vector3(140, 8, -560), Vector3(2950, 8, -2900)]:
		_view(v, 20.0, -20.0); p._centre = Vector3.INF
		for i in p.edge.size(): p.used[i] = 0
		p.alive = 0; p.prefill(); var last := {}
		for k in 30 * 45:
			_tick(); p.step(DT)
			if k < 240 or k % 6 != 0: continue
			p._now = w.time; var g := {}; var cam := w.camera.global_position
			for i in p.edge.size():
				if not p.used[i] or p.position_of(i).distance_to(cam) > 130.0 or p.mode[i] == p.Mode.LEAVE: continue
				var q := p.position_of(i); bodies += 1; var c := Vector2i(floori(q.x), floori(q.z))
				if p.mode[i] == p.Mode.WALK and p.speed[i] < 0.5: slow += 1
				for x in range(-1, 2):
					for y in range(-1, 2):
						for o: int in g.get(c + Vector2i(x, y), []):
							var d := q.distance_to(p.position_of(o))
							if d < 0.28: touch += 1; var hd := cos(p.yaw[i] - p.yaw[o]); var kd := "%s/%s %s" % [p.Mode.keys()[mini(p.mode[i], p.mode[o])], p.Mode.keys()[maxi(p.mode[i], p.mode[o])], "same way" if hd > 0.5 else ("opposing" if hd < -0.5 else "crossing")]; kinds[kd] = kinds.get(kd, 0) + 1
				g.get_or_add(c, []).append(i)
	check(bodies > 3000 and float(touch) / bodies < 0.01, "people do not walk through one another: %.2f %% of %d close-range samples touch" % [100.0 * touch / maxi(bodies, 1), bodies])
	print("INFO contacts by situation: ", kinds)
	check(float(slow) / maxi(bodies, 1) < 0.08, "the crowd keeps moving (%.1f %% held up)" % [100.0 * slow / maxi(bodies, 1)])

## The map itself: roads run on, buildings stand on the ground, nothing stands in a street.
func _city() -> void:
	var net := w.net; var d := w.data.district; var ends := 0; var inner := 0; var lone := []; var deg := PackedInt32Array(); deg.resize(net.nodes.size())
	for e in net.length.size(): deg[net.a[e]] += 1; deg[net.b[e]] += 1
	for e in net.length.size():
		if net.cls[e] > 5: continue
		for n in [net.a[e], net.b[e]]:
			inner += 1; var p := net.nodes[n]
			if deg[n] == 1 and d.grow(-60.0).has_point(p): ends += 1; lone.append("%s c%d" % [p.round(), net.cls[e]])
	check(ends < inner * 0.006, "main streets do not stop dead: %d of %d ends %s" % [ends, inner, lone.slice(0, 12)])
	var steep := 0; var jump := 0
	for e in net.length.size():
		var q := net.pts[e]
		for i in q.size() - 1:
			var l := Vector2(q[i].x, q[i].z).distance_to(Vector2(q[i + 1].x, q[i + 1].z)); if l > 2.0 and absf(q[i].y - q[i + 1].y) / l > 0.16: steep += 1
		for n in [[net.a[e], q[0]], [net.b[e], q[-1]]]:
			for o in net.out[n[0]]:
				var oq := net.pts[o >> 1]; var y := oq[0].y if net.a[o >> 1] == n[0] else oq[-1].y
				if absf(y - n[1].y) > 0.6: jump += 1
	check(steep < 12, "ramps are drivable (%d segments steeper than 16 %%)" % steep); check(jump < 12, "road decks meet at the same height (%d steps)" % jump)
	await _flight()
	var gaps := []; var miss := 0; var tiles := {}; var idx: Dictionary = w.data.index.city
	for n: String in idx: if n.begins_with("bld1_"): var k := n.split("_"); tiles[Vector2i(floori(int(k[1]) / 6.0), floori(int(k[2]) / 6.0))] = true; if not idx.has("bld0_%s_%s" % [k[1], k[2]]) or not idx.has("groundf_%s_%s" % [k[1], k[2]]): miss += 1; gaps.append(n)
	for t: Vector2i in tiles: if not idx.has("bldt_%d_%d" % [t.x, t.y]) or not idx.has("groundt_%d_%d" % [t.x, t.y]): miss += 1
	check(miss == 0, "every block exists at all levels of detail (%d gaps in %d tiles) %s" % [miss, tiles.size(), gaps])
	var inroad := {}; var seen := 0
	for k: String in ["tree", "lamp", "hydrant", "bench", "bin", "mailbox", "subway", "busstop", "vendor", "stander", "scaffold", "materials", "excavator"]:
		for key: Vector2i in w.data.props.get(k, {}):
			var a: PackedFloat32Array = w.data.props[k][key]
			for i in range(0, a.size(), 7):
				seen += 1
				if w.data.height(a[i], a[i + 2]) > 8.0 and _deep(Vector3(a[i], 0, a[i + 2])): inroad[k] = inroad.get(k, 0) + 1
	var s := 0
	for k in inroad: s += inroad[k]
	check(s < seen * 0.005, "little street furniture stands at or under buildings: %d of %d %s (exact check: tools/pipeline/check.py)" % [s, seen, inroad])

func _idle() -> void:
	var g := 0
	while g < 3000 and (g < 30 or not w.streamer.is_idle()): await process_frame; g += 1

func _streaming() -> void:
	var s := w.streamer; var c := w.camera; _view(AerialCamera.HERO_POS, -10.9, -25.9); s._clock = 0.0; await _idle(); s._clock = 0.0; await _idle()
	var nodes0 := Performance.get_monitor(Performance.OBJECT_NODE_COUNT); var base := s.loaded; var peak := 0; var mem: Array[float] = []
	for lap in 3:
		for p in [Vector3(300, 120, -300), Vector3(900, 90, -1300), Vector3(1500, 110, 100), Vector3(-100, 60, -900), AerialCamera.HERO_POS]: _view(p, 20.0, -30.0); s._clock = 0.0; await _idle(); s._clock = 0.0; await _idle(); peak = maxi(peak, s.loaded)
		mem.append(OS.get_static_memory_usage() / 1048576.0)
	check(peak > base, "detail chunks load as the camera descends (%d from the air, up to %d low down)" % [base, peak]); check(s.loaded == base, "chunks are released again (%d)" % s.loaded)
	check(absf(Performance.get_monitor(Performance.OBJECT_NODE_COUNT) - nodes0) < 20, "node count returns to its start value (%d, %d)" % [nodes0, Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
	check(mem[2] - mem[1] < 6.0, "memory is steady between laps (%.0f, %.0f, %.0f MB)" % mem)
	for p in 3: w.quality.apply_preset(p); await _idle()
	check(s._scaled.all(func(g: Variant) -> bool: return is_instance_valid(g)), "quality can change after chunks were released")
	var hidden := 0
	for k: CityStreamer.Chunk in s.chunks.values(): for m in k.lite: if m.visible == (k.full != null): hidden += 1
	check(hidden == 0, "each chunk shows exactly one level of detail")
	_parked_near()
	# camera: never inside a building, even when pushed through the densest blocks
	var inside := 0
	for i in 400: c.goal = Vector3(randf_range(-100, 800), 3.0, randf_range(-1200, 200)); c.set_process(false); c._process(0.1); for j in 12: c._process(0.1)
	for i in 60:
		c.goal = Vector3(randf_range(-100, 800), 3.0, randf_range(-1200, 200))
		for j in 40: c._process(0.1)
		if c.position.y < w.data.height(c.position.x, c.position.z) - 0.2: inside += 1
	check(inside == 0, "camera never rests inside a building (%d of 60 random pushes)" % inside)

func _parked_near() -> void:
	var s := w.streamer; var ok := 0; var tried := 0
	for c: CityStreamer.Chunk in s.chunks.values():
		if c.full == null or c.parked.is_empty() or tried >= 8: continue
		var p: Vector4 = c.parked[0][1]; tried += 1; w.camera.global_position = Vector3(p.x + 3.0, p.y + 2.0, p.z); s._near_parked(); var n := 0
		for m: MultiMesh in s._near.values(): n += m.visible_instance_count
		if n > 0: ok += 1
	check(tried > 0 and ok == tried, "parked cars next to the viewer are drawn in full detail (%d of %d places)" % [ok, tried])

func _key(k: Key) -> void:
	var e := InputEventKey.new(); e.keycode = k; e.pressed = true; w.hud._unhandled_key_input(e)

func _systems() -> void:
	var q := w.quality; q.auto = true; q.apply_preset(Quality.MEDIUM)
	for i in 30 * 8: q.tick(DT, 60.0 if i % 30 else 12.0)
	check(q.auto_step == 0, "a single slow frame changes nothing")
	for i in 30 * 16: q.tick(DT, 22.0)
	check(q.auto_step >= 1 and q.v.render_scale < 0.8, "sustained low frame rate reduces quality (step %d, scale %.2f)" % [q.auto_step, q.v.render_scale])
	for i in 30 * 200: q.tick(DT, 20.0)
	check(q.auto_step == 5 and q.v.render_scale >= 0.5, "reduction stops at its floor (scale %.2f)" % q.v.render_scale)
	for i in 30 * 400: q.tick(DT, 60.0)
	check(q.auto_step == 0 and is_equal_approx(q.v.render_scale, 0.8), "quality recovers when there is headroom")
	for p in 3: q.apply_preset(p); check(w.traffic.target == q.v.vehicles and w.people.target == q.v.people and is_equal_approx(w.get_viewport().scaling_3d_scale, q.v.render_scale), "%s preset reaches every manager" % Quality.NAMES[p])
	w.hud.widgets.vehicles.value = 100; check(w.traffic.target == 100 and not q.auto, "moving a slider applies it and leaves automatic mode")
	for i in 30 * 60: _tick(); w.traffic.step(DT)
	check(w.traffic.alive < 700, "surplus vehicles drive off and are pooled (%d left of 750)" % w.traffic.alive)
	_key(KEY_TAB); check(w.hud.panel.visible, "Tab opens the settings"); _key(KEY_F3); check(w.hud.dbg_box.visible and w.hud.stats().contains("Draw calls"), "F3 shows the performance monitor")
	_key(KEY_SPACE); check(w.paused, "Space pauses"); _key(KEY_SPACE)
	for m in 4: w.camera.set_mode(m); for i in 60: w.camera._process(0.05)
	check(w.camera.position.y < 8.0, "street-level mode stands on the ground (%.1f m)" % w.camera.position.y)
	w.camera.reset(); for i in 200: w.camera._process(0.05)
	check(w.camera.position.distance_to(AerialCamera.HERO_POS) < 2.0, "R returns to the reference view")
	var land := 0; var n := 0
	for k in 30 * 240:
		_tick(); w.vessels.step(DT)
		if k % 60 == 0: for b in w.vessels.boats: n += 1; if w.data.is_water(b.node.position.x, b.node.position.z) < 0.5 and w.data.context.has_point(Vector2(b.node.position.x, b.node.position.z)): land += 1
	check(float(land) / n < 0.03, "vessels keep to the water (%.1f %% of samples touch a 16 m shore cell)" % [100.0 * land / n])
	w.set_night(1.0); check(w.env.night == 1.0 and w.env.sun.light_energy < 0.2, "night hooks respond"); w.set_night(0.0)
	q.apply_preset(Quality.MEDIUM); var a := w.audio; w.camera.jump(Vector3(96, 6, -388), -32, 0, 60); w._update_focus()
	for i in 30 * 60: _tick(); w.traffic.step(DT); w.people.step(DT)
	for i in 200: a._process(0.05)
	var low := a.level.duplicate(); w.camera.reset(); for i in 300: w.camera._process(0.05); a._process(0.05)
	check(low.street > a.level.street and low.steps >= a.level.steps, "street sound fades with altitude (%.2f to %.2f)" % [low.street, a.level.street]); check(a.level.wind > low.wind, "wind grows with altitude (%.2f to %.2f)" % [low.wind, a.level.wind])

## The number keys: the streets must be alive, and the view free, when the camera gets there.
func _flight() -> void:
	w.traffic.prefill(); w.people.prefill()
	for place in AerialCamera.PLACES.size():
		w.camera.jump(AerialCamera.HERO_POS, -10.9, -25.9); w._update_focus(); w.traffic.step(DT); w.people.step(DT); w.camera.fly_to(place); var k := 0
		while not w.camera._trip.is_empty() and k < 30 * 20: w.camera._process(DT); w._update_focus(); _tick(); w.traffic.step(DT); w.people.step(DT); k += 1
		for j in 30: w.camera._process(DT); w._update_focus(); _tick(); w.traffic.step(DT); w.people.step(DT)
		var n := 0; var m := 0; var far := 0
		for i in w.traffic.edge.size(): if w.traffic.used[i]: n += 1; far += int(w.traffic.pos[i].distance_to(w.focus) > w.focus_radius * 1.65)
		for i in w.people.edge.size(): if w.people.used[i] and w.people.from[i].distance_to(w.focus) < w.people._r * 1.4: m += 1
		var goal: Vector3 = AerialCamera.PLACES[place][1]
		check(far < n * 0.1 and n > 300 and m > 600 and w.camera.position.distance_to(goal) < 2.0, "flight to %s arrives in living streets: %d of %d vehicles there, %d of %d people, %.0f m off" % [AerialCamera.PLACES[place][0], n - far, n, m, w.people.alive, w.camera.position.distance_to(goal)])
