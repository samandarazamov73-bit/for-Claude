class_name RoadNetwork
extends RefCounted
## The real street graph: geometry, lanes, junctions, signals, kerbside parking and the sidewalk graph.

const GREEN := 26.0
const AMBER := 29.5
const SERVICE := 8
var a: PackedInt32Array; var b: PackedInt32Array; var pts: Array[PackedVector3Array] = []; var cum: Array[PackedFloat32Array] = []; var length: PackedFloat32Array
var oneway: PackedInt32Array; var n0: PackedInt32Array; var n1: PackedInt32Array; var lane_w: PackedFloat32Array; var base: PackedFloat32Array; var half: PackedFloat32Array
var t0: PackedFloat32Array; var t1: PackedFloat32Array; var ph0: PackedInt32Array; var ph1: PackedInt32Array; var cls: PackedInt32Array; var elevated: PackedInt32Array
var node_signal: PackedInt32Array; var node_junction: PackedInt32Array; var nodes: PackedVector2Array; var out: Array[PackedInt32Array] = []
var signals: PackedFloat32Array; var bus_stops: Dictionary = {}
var ped_nodes: PackedVector2Array; var ped_edges: Array = []; var ped_adj: Array[PackedInt32Array] = []
var _park: Dictionary = {}; var _cells: Dictionary = {}; var _ped_cells: Dictionary = {}       ## 256 m cell -> edges / sidewalks / kerbside sides
var fwd := Vector3.FORWARD; var _kerbs: Array[Vector2i] = []

func _init(d: Dictionary) -> void:
	for n in d.nodes: nodes.append(Vector2(n[0], n[1])); out.append(PackedInt32Array())
	node_signal = PackedInt32Array(d.node_signal); node_junction = PackedInt32Array(d.node_junction); signals = PackedFloat32Array(d.signals)
	var k := 0
	for e: Dictionary in d.edges:
		a.append(int(e.a)); b.append(int(e.b)); var p: PackedFloat32Array = e.p; var q := PackedVector3Array(); var c := PackedFloat32Array([0.0])
		for i in range(0, p.size(), 3): q.append(Vector3(p[i], p[i + 1], p[i + 2])); if i > 0: c.append(c[-1] + q[-1].distance_to(q[-2]))
		pts.append(q); cum.append(c); length.append(c[-1]); var ow := int(e.ow); oneway.append(ow); var n: Array = e.n
		n0.append(int(n[0]) if ow >= 0 else 0); n1.append(int(n[1]) if ow == 0 else (int(n[0]) if ow < 0 else 0))
		lane_w.append(e.w); base.append(e.o); half.append(e.hw); t0.append(e.t[0]); t1.append(e.t[1]); ph0.append(int(e.ph[0])); ph1.append(int(e.ph[1])); cls.append(int(e.c)); elevated.append(int(e.lv))
		if ow >= 0: out[int(e.a)].append(k * 2)
		if ow <= 0: out[int(e.b)].append(k * 2 + 1)
		var mid := q[q.size() / 2]; _cells.get_or_add(Vector2i(floori(mid.x / 256.0), floori(mid.z / 256.0)), []).append(k)
		if int(e.pk[1]) and not elevated[k]: _kerbs.append(Vector2i(k, 1))
		if int(e.pk[0]) and not elevated[k]: _kerbs.append(Vector2i(k, -1))
		k += 1
	for s in d.bus:
		var e := int(s[0]); if not bus_stops.has(e): bus_stops[e] = PackedFloat32Array()
		bus_stops[e].append(s[1])
	for p in d.ped_nodes: ped_nodes.append(Vector2(p[0], p[1])); ped_adj.append(PackedInt32Array())
	for e in d.ped_edges: ped_adj[int(e[0])].append(ped_edges.size()); ped_adj[int(e[1])].append(ped_edges.size()); ped_edges.append([int(e[0]), int(e[1]), int(e[2]), int(e[3]), int(e[4]), _v2(e[5]), _v2(e[6])])
	for e in ped_edges.size(): var c := (ped_nodes[ped_edges[e][0]] + ped_nodes[ped_edges[e][1]]) * 0.5; _ped_cells.get_or_add(Vector2i(floori(c.x / 256.0), floori(c.y / 256.0)), []).append(e)
	for q in _kerbs: _parking(q.x, q.y)

static func _v2(p: PackedFloat32Array) -> PackedVector2Array:
	var q := PackedVector2Array(); q.resize(p.size() / 2)
	for i in q.size(): q[i] = Vector2(p[i * 2], p[i * 2 + 1])
	return q

## Edges whose middle lies in the cells touched by a circle.
func edges_near(c: Vector2, r: float, ped := false) -> PackedInt32Array:
	var o := PackedInt32Array(); var g := _ped_cells if ped else _cells
	for i in range(floori((c.x - r) / 256.0), floori((c.x + r) / 256.0) + 1):
		for j in range(floori((c.y - r) / 256.0), floori((c.y + r) / 256.0) + 1): if g.has(Vector2i(i, j)): o.append_array(PackedInt32Array(g[Vector2i(i, j)]))
	return o

## 2 green, 1 amber, 0 red. The signal shader evaluates the same expression.
func signal_state(group: int, phase: int, time: float) -> int:
	var t := fmod(time + signals[group] + (32.0 if phase == 1 else 0.0), 64.0)
	return 2 if t < GREEN else (1 if t < AMBER else 0)

## Short link between two corners of one large signalled intersection: part of the junction, no stop line of its own.
func internal_link(e: int, dir: int) -> bool:
	var g := node_signal[end_node(e, dir)]; return g >= 0 and length[e] < 24.0 and node_signal[end_node(e, 1 - dir)] == g

func lanes(e: int, dir: int) -> int: return n0[e] if dir == 0 else n1[e]
func lane_offset(e: int, dir: int, lane: float) -> float:
	if dir == 0: return base[e] + lane_w[e] * ((n1[e] if oneway[e] == 0 else 0) + lane + 0.5)
	return base[e] + lane_w[e] * (n1[e] - lane - 0.5)
func trim_end(e: int, dir: int) -> float: return t1[e] if dir == 0 else t0[e]
func trim_start(e: int, dir: int) -> float: return t0[e] if dir == 0 else t1[e]
func end_node(e: int, dir: int) -> int: return b[e] if dir == 0 else a[e]

## Position at distance s in travel direction with a lateral offset; also sets `fwd`.
func pose(e: int, dir: int, s: float, off: float) -> Vector3:
	var c := cum[e]; var q := pts[e]; var d := clampf(s if dir == 0 else length[e] - s, 0.0, length[e]); var i := 0
	while i < c.size() - 2 and c[i + 1] < d: i += 1
	var t := (q[i + 1] - q[i]) / maxf(0.001, c[i + 1] - c[i]); var p := q[i] + t * (d - c[i])
	fwd = t if dir == 0 else -t
	return Vector3(p.x - t.z * off, p.y, p.z + t.x * off)

func _parking(e: int, side: int) -> void:
	var s := t0[e] + 8.0; var stops: PackedFloat32Array = bus_stops.get(e, PackedFloat32Array())
	while s < length[e] - t1[e] - 7.0:
		var h := hash(Vector3(e, side, s)); var near_stop := false
		for q in stops: near_stop = near_stop or absf(q - s) < 16.0
		if h % 100 < 74 and not near_stop:
			var p := pose(e, 0 if side > 0 else 1, s if side > 0 else length[e] - s, side * (half[e] - 1.12)); var k := Vector2i(floori(p.x / 256.0), floori(p.z / 256.0))
			if not _park.has(k): _park[k] = []
			_park[k].append(Vector4(p.x, p.y, p.z, atan2(-fwd.x, -fwd.z)))
		s += 6.3

func parking_in(k: Vector2i) -> Array: return _park.get(k, [])
