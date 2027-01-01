class_name AmbientAudio
extends Node3D
## Mixes a few looping beds by altitude and surroundings, plus a small pool of spatial one-shots.

const BEDS: Array[String] = ["city_far", "street", "crowd", "steps", "wind", "water", "park", "construction", "heli"]
var world: World; var beds := {}; var level := {}; var pool: Array[AudioStreamPlayer3D] = []; var engines: Array[AudioStreamPlayer3D] = []
var shots := {}; var _clock := 0.0; var _horn := 4.0; var _siren := 25.0; var master := 0.8; var _next := 0
var _near := {"trees": 0.0, "water": 0.0, "site": 0.0}

func setup(w: World) -> void:
	world = w
	for b in BEDS:
		var p := AudioStreamPlayer.new(); p.stream = load("res://assets/audio/%s.ogg" % b); p.volume_db = -80.0; add_child(p); beds[b] = p; level[b] = 0.0
	for s in ["horn1", "horn2", "siren", "shiphorn", "busair"]: shots[s] = load("res://assets/audio/%s.ogg" % s)
	for i in 8: var p := AudioStreamPlayer3D.new(); p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE; add_child(p); pool.append(p)
	for i in 4: var p := AudioStreamPlayer3D.new(); p.stream = load("res://assets/audio/engine.ogg"); p.unit_size = 5.0; p.max_distance = 70.0; p.volume_db = -6.0; add_child(p); engines.append(p)

func event(n: String, at: Vector3, reach: float) -> void:
	if world.camera.global_position.distance_to(at) > reach * 1.3: return
	var p := pool[_next]; _next = (_next + 1) % pool.size()
	if p.playing and p.get_playback_position() < 0.6: return
	p.stream = shots[n]; p.global_position = at; p.unit_size = reach * 0.12; p.max_distance = reach; p.pitch_scale = randf_range(0.93, 1.07); p.volume_db = linear_to_db(master); p.play()

func _process(dt: float) -> void:
	_clock -= dt
	if _clock <= 0.0: _clock = 0.4; _listen()
	for b in BEDS:
		var p: AudioStreamPlayer = beds[b]; var want: float = 0.0 if world.paused else level[b]; var cur := db_to_linear(p.volume_db); cur = lerpf(cur, want * master, 1.0 - exp(-dt * 1.8)); p.volume_db = linear_to_db(maxf(cur, 0.0001))
		if cur > 0.004 and not p.playing: p.play(randf() * 6.0)
		elif cur < 0.002 and want < 0.002 and p.playing: p.stop()           # silent beds are really stopped
	if world.paused: return
	var c := world.camera.global_position; _horn -= dt; _siren -= dt
	if _horn <= 0.0: _horn = randf_range(3.5, 13.0); var t := world.traffic; var i := randi() % maxi(1, t.edge.size()); if t.used[i] and t.v[i] < 2.0 and t.pos[i].distance_to(c) < 260.0: event("horn1" if randf() < 0.6 else "horn2", t.pos[i], 260.0)
	if _siren <= 0.0: _siren = randf_range(45, 120); event("siren", world.focus + Vector3(randf_range(-500, 500), 10, randf_range(-500, 500)), 1600.0)

func _listen() -> void:
	var c := world.camera.global_position; var h := c.y - 2.6; var low := clampf(1.0 - h / 130.0, 0.0, 1.0); low *= low; var key := Vector2i(floori(c.x / 256.0), floori(c.z / 256.0)); var cars := 0.0; var folk := 0.0; var t := world.traffic; var best := []
	if h < 220.0:
		for i in t.edge.size():
			if not t.used[i]: continue
			var d := t.pos[i].distance_to(c)
			if d < 110.0: cars += (0.35 + t.v[i] * 0.08) / (1.0 + d * 0.05)
			if d < 60.0 and t.kind[i] != TrafficManager.CYCLIST: best.append([d, i])
		var q := world.people
		for i in range(0, q.edge.size(), 2): if q.used[i] and q.from[i].distance_squared_to(c) < 1600.0: folk += 1.0
	best.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for k in engines.size():
		var p := engines[k]
		if k < best.size() and not world.paused: p.global_position = t.pos[best[k][1]]; p.pitch_scale = 0.75 + t.v[best[k][1]] * 0.045; if not p.playing: p.play(randf() * 4.0)
		elif p.playing: p.stop()
	var trees := 0.0; var td: Dictionary = world.data.props["tree"]
	if h < 90.0 and td.has(key): var a: PackedFloat32Array = td[key]; for i in range(0, a.size(), 21): if Vector2(a[i] - c.x, a[i + 2] - c.z).length_squared() < 2500.0: trees += 1.0
	var wet := 0.0
	if h < 120.0: for a in 8: for r: float in [20.0, 60.0]: var o := c + Vector3(cos(a * PI / 4.0), 0, sin(a * PI / 4.0)) * r; wet += _is_water(o) / r
	var site := 0.0; var cd: Dictionary = world.data.props.get("crane", {})
	for ck in cd: for i in range(0, cd[ck].size(), 7): site = maxf(site, 1.0 - c.distance_to(Vector3(cd[ck][i], 2, cd[ck][i + 2])) / 190.0)
	level["city_far"] = clampf(0.22 + h / 700.0, 0.0, 0.62) * clampf(1.6 - h / 2600.0, 0.35, 1.0); level["street"] = clampf(cars * 0.16, 0.0, 0.85) * low; level["crowd"] = clampf(folk * 0.035, 0.0, 0.55) * low; level["steps"] = clampf(folk * 0.03, 0.0, 0.3) * low * low
	level["wind"] = clampf((h - 50.0) / 700.0, 0.0, 0.6); level["water"] = clampf(wet * 4.0, 0.0, 0.65) * low; level["park"] = clampf(trees * 0.07, 0.0, 0.6) * low * clampf(1.2 - cars * 0.06, 0.25, 1.0); level["construction"] = clampf(site, 0.0, 0.7) * low; level["heli"] = clampf(1.0 - c.distance_to(world.life.heli.position) / 650.0, 0.0, 0.8)

func _is_water(p: Vector3) -> float: return world.data.is_water(p.x, p.z)
