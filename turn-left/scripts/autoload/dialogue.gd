extends Node
## Диалоги: озвучка + субтитры + огибающая для губ. Работает как автомат в _process, без корутин,
## поэтому реплику всегда можно прервать, пропустить или перезапустить сцену без «зависших» await.
##   Dialogue.start("s1_01")            — сказать сейчас
##   Dialogue.queue(["s1_02","s1_03"])  — разговор по очереди
##   Dialogue.busy()                    — ещё говорят?

signal line_started(id: String, who: String)
signal line_ended(who: String)

## Паузы между репликами разговора (живой ритм: иногда перебивают, иногда думают).
const GAP := Vector2(0.2, 0.75)
const COLORS := {"saman": Color("e9e4d4"), "sabina": Color("f2c9b0"), "jasur": Color("a9cbe0"), "anora": Color("d9b8d8"), "nav": Color("f0b429")}
const TTS_PITCH := {"saman": 0.8, "jasur": 1.0, "sabina": 1.3, "anora": 1.08, "nav": 1.15}

var data: Dictionary = {}
var current := ""
var speaker := ""
var spoken: Dictionary = {}       ## какие реплики уже звучали (для тестов)

var _queue: Array = []
var _t := 0.0
var _dur := 0.0
var _gap := 0.0
var _env := ""
var _heads: Dictionary = {}       # имя -> Node3D у рта
var _p2: AudioStreamPlayer
var _p3: AudioStreamPlayer3D
var _tts := false
var _tts_voice: Dictionary = {}


func _ready() -> void:
	var f := FileAccess.open("res://data/dialogue.json", FileAccess.READ)
	if f:
		data = JSON.parse_string(f.get_as_text())
	_p2 = AudioStreamPlayer.new()
	_p2.bus = "Voice"
	add_child(_p2)
	_p3 = AudioStreamPlayer3D.new()
	_p3.bus = "Voice"
	_p3.unit_size = 7.0
	_p3.max_distance = 140.0
	_p3.max_db = 2.0
	_p3.panning_strength = 0.8
	_p3.attenuation_filter_cutoff_hz = 9000.0
	add_child(_p3)


func bind_head(who: String, head: Node3D) -> void:
	_heads[who] = head


func start(id: String, interrupt := true) -> void:
	if interrupt:
		_queue.clear()
	_say(id)


func queue(ids: Array) -> void:
	_queue.append_array(ids)
	if current == "":
		_gap = minf(_gap, 0.05)


## Голова говорящего. После смены карты в словаре остаются удалённые узлы — их отбрасываем.
func _head_of(who: String) -> Node3D:
	if _heads.has(who) and is_instance_valid(_heads[who]):
		return _heads[who]
	_heads.erase(who)
	return null


func busy() -> bool:
	return current != "" or not _queue.is_empty()


func stop() -> void:
	_queue.clear()
	_end()


func text(id: String) -> String:
	return data[id][Settings.language] if data.has(id) else id


func _say(id: String) -> void:
	_end()
	if not data.has(id):
		push_error("Нет реплики " + id)
		return
	var d: Dictionary = data[id]
	current = id
	speaker = d.who
	spoken[id] = true
	_t = 0.0
	_dur = float(d.dur.get(Settings.language, 2.0))
	_env = d.env.get(Settings.language, "")
	_tts = false
	var path := "res://audio/voice/%s/%s.ogg" % [Settings.language, id]
	var fast := Engine.time_scale > 1.3
	if ResourceLoader.exists(path) and not fast:
		_play(load(path), d.whisper)
	else:
		_env = ""
		if not fast:
			_fallback_voice(id, d)
	Hud.subtitle(Loc.speaker(speaker), d[Settings.language], COLORS.get(speaker, Color.WHITE))
	line_started.emit(id, speaker)


func _play(s: AudioStream, whisper: bool) -> void:
	var h := _head_of(speaker)
	if speaker != "saman" and is_instance_valid(h) and h.is_inside_tree():
		_p3.global_position = h.global_position
		_p3.stream = s
		_p3.unit_size = 5.0 if whisper else 8.0
		_p3.volume_db = 4.0 if whisper else 2.0
		_p3.play()
	else:
		_p2.stream = s
		_p2.volume_db = 1.0 if whisper else -1.5
		_p2.play()


## Нет записи для этой реплики: крик — из банка звуков, обычная речь — системный голос ОС, если он есть.
func _fallback_voice(id: String, d: Dictionary) -> void:
	var tag: String = d.get("tag", "")
	if tag.contains("scream"):
		var h := _head_of(speaker)
		var n := "scream_f" if speaker in ["sabina", "anora"] else "scream_m"
		if is_instance_valid(h) and speaker != "saman":
			Sfx.play_at(n, h.global_position, 0.0, 12.0, 0.04, "Voice")
		else:
			Sfx.play(n, -4.0, 0.03, "Voice")
		return
	if not Settings.system_voice or not DisplayServer.has_feature(DisplayServer.FEATURE_TEXT_TO_SPEECH):
		return
	var l: String = Settings.language
	if not _tts_voice.has(l):
		_tts_voice[l] = DisplayServer.tts_get_voices_for_language(l)
	var v: PackedStringArray = _tts_voice[l]
	if v.is_empty():
		return
	var female := speaker in ["sabina", "anora", "nav"]
	_tts = true
	DisplayServer.tts_speak(d[l], v[v.size() - 1 if female else 0], int(100 * Settings.volume * Settings.voice_volume * (0.55 if d.whisper else 0.9)), TTS_PITCH.get(speaker, 1.0), 1.08, 0, true)


func _process(dt: float) -> void:
	if current != "":
		_t += dt
		var h := _head_of(speaker)
		if _p3.playing and is_instance_valid(h) and h.is_inside_tree():
			_p3.global_position = h.global_position
		if Input.is_action_just_pressed("skip_line") and _t > 0.25:
			_t = 1e6
		var hold := _tts and DisplayServer.tts_is_speaking() and _t < _dur * 2.0
		if _t >= _dur and not hold:
			_end()
			_gap = randf_range(GAP.x, GAP.y)
	elif not _queue.is_empty():
		_gap -= dt
		if _gap <= 0.0:
			_say(_queue.pop_front())


func _end() -> void:
	if current == "":
		return
	if _tts:
		DisplayServer.tts_stop()
	_tts = false
	_p2.stop()
	_p3.stop()
	var was := speaker
	current = ""
	speaker = ""
	Hud.subtitle("", "")
	line_ended.emit(was)


## 0..1 — насколько открыт рот у говорящего. Огибающая посчитана при сборке озвучки (15 значений в секунду).
func mouth(who: String) -> float:
	if who != speaker or current == "":
		return 0.0
	if _env != "":
		var i := int(_t * 15.0)
		if i >= _env.length():
			return 0.0
		var a := float(_env.unicode_at(i) - 48)
		var b := float(_env.unicode_at(mini(i + 1, _env.length() - 1)) - 48)
		return lerpf(a, b, fmod(_t * 15.0, 1.0)) / 9.0
	return maxf(0.0, sin(_t * 17.0) * 0.45 + sin(_t * 9.3 + 1.0) * 0.35) * float(_t < _dur - 0.3)
