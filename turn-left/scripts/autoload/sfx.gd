extends Node
## Звуковой банк. Sfx.play("twig"), Sfx.play_at("step_dirt", pos), Sfx.loop("fire", node).
## Варианты вида twig_1..N выбираются случайно без повтора подряд. Если файла нет — звук синтезируется процедурно.

const DIRS := ["res://audio/sfx/", "res://audio/loop/", "res://audio/music/"]

var _bank: Dictionary = {}      # имя -> Array[AudioStream]
var _last: Dictionary = {}
var _pool: Array[AudioStreamPlayer] = []
var _pool3d: Array[AudioStreamPlayer3D] = []
var _music: AudioStreamPlayer
var _music_name := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in 12:
		var a := AudioStreamPlayer.new()
		add_child(a)
		_pool.append(a)
	for i in 24:
		var b := AudioStreamPlayer3D.new()
		b.attenuation_filter_cutoff_hz = 7000.0
		b.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		add_child(b)
		_pool3d.append(b)


func streams(n: String) -> Array:
	if _bank.has(n):
		return _bank[n]
	var out: Array = []
	for d: String in DIRS:
		if ResourceLoader.exists(d + n + ".ogg"):
			out.append(load(d + n + ".ogg"))
			break
		var i := 1
		while ResourceLoader.exists("%s%s_%d.ogg" % [d, n, i]):
			out.append(load("%s%s_%d.ogg" % [d, n, i]))
			i += 1
		if not out.is_empty():
			break
	if out.is_empty():
		push_warning("Нет файла звука '%s' — синтезирую" % n)
		out.append(ProceduralAudio.make(n))
	_bank[n] = out
	return out


func pick(n: String) -> AudioStream:
	var a := streams(n)
	if a.size() == 1:
		return a[0]
	var i := randi() % a.size()
	if i == _last.get(n, -1):
		i = (i + 1) % a.size()
	_last[n] = i
	return a[i]


func play(n: String, db := 0.0, pitch_jitter := 0.0, bus := "World") -> AudioStreamPlayer:
	for a in _pool:
		if not a.playing:
			a.stream = pick(n)
			a.volume_db = db
			a.bus = bus
			a.pitch_scale = 1.0 + randf_range(-pitch_jitter, pitch_jitter)
			a.play()
			return a
	return _pool[0]


func ui(n: String, db := 0.0) -> void:
	play(n, db, 0.0, "UI")


func play_at(n: String, pos: Vector3, db := 0.0, radius := 8.0, pitch_jitter := 0.05, bus := "World") -> AudioStreamPlayer3D:
	for a in _pool3d:
		if not a.playing:
			a.stream = pick(n)
			a.global_position = pos
			a.volume_db = db
			a.unit_size = radius
			a.max_distance = radius * 14.0
			a.bus = bus
			a.pitch_scale = 1.0 + randf_range(-pitch_jitter, pitch_jitter)
			a.play()
			return a
	return _pool3d[0]


## Постоянная петля. host = Node3D — звук в пространстве, иначе просто в ушах. Живёт, пока жив host.
func loop(n: String, host: Node, db := 0.0, fade := 1.0, radius := 6.0, bus := "World") -> Node:
	var a: Node
	if host is Node3D:
		var q := AudioStreamPlayer3D.new()
		q.unit_size = radius
		q.max_distance = radius * 16.0
		q.attenuation_filter_cutoff_hz = 6000.0
		a = q
	else:
		a = AudioStreamPlayer.new()
	a.stream = pick(n)
	a.bus = bus
	a.volume_db = -60.0 if fade > 0.0 else db
	host.add_child(a)
	a.play(randf() * minf(4.0, a.stream.get_length()))
	if fade > 0.0:
		create_tween().bind_node(a).tween_property(a, "volume_db", db, fade).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	return a


func volume(a: Node, db: float, time := 1.0) -> void:
	if is_instance_valid(a):
		create_tween().bind_node(a).tween_property(a, "volume_db", db, time)


func stop(a: Node, fade := 1.0) -> void:
	if not is_instance_valid(a):
		return
	var tw := create_tween().bind_node(a)
	tw.tween_property(a, "volume_db", -60.0, maxf(fade, 0.01))
	tw.tween_callback(a.queue_free)


func music(n: String, db := -6.0, fade := 2.5) -> void:
	if n == _music_name:
		if is_instance_valid(_music):
			volume(_music, db, fade)
		return
	_music_name = n
	stop(_music, fade)
	_music = null
	if n != "":
		_music = loop(n, self, db, fade, 6.0, "Music")


## Приглушить мир (внутри палатки, дома, при потере сознания). hz=20000 — выключено.
func muffle(hz: float, time := 0.6) -> void:
	var b := AudioServer.get_bus_index("World")
	var fx: AudioEffectLowPassFilter = AudioServer.get_bus_effect(b, 0)
	AudioServer.set_bus_effect_enabled(b, 0, true)
	var tw := create_tween()
	tw.tween_property(fx, "cutoff_hz", hz, time)
	if hz >= 19000.0:
		tw.tween_callback(func() -> void: AudioServer.set_bus_effect_enabled(b, 0, false))


func silence_all() -> void:
	for a in _pool:
		a.stop()
	for a in _pool3d:
		a.stop()
	if is_instance_valid(_music):
		_music.queue_free()
	_music = null
	_music_name = ""
