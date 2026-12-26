class_name Npc
extends Node3D
## Персонаж: модель Rocketbox, 47 анимаций, ходьба с обходом деревьев, следование, взгляд, губы.

signal arrived

const LIB := "res://assets/anim/people.res"
const FEMALE := ["sabina", "anora"]
static var _speeds: Dictionary = {}
static var _lib: AnimationLibrary

var who := "sabina"
var world: Node                     ## нужен метод height(x, z) и trunks_near(p); без него земля плоская
var skel: Skeleton3D
var rig: HeadRig
var head: Node3D                    ## точка у рта (звук, взгляд других)
var moving := false
var speed := 1.2
var ground_lock := true
var steps_sound := "step_dirt"
var step_db := -14.0
var follow_target: Node3D
var follow_offset := Vector2(0.9, 1.1)   ## x — вбок, y — позади
var can_run := true
var torch: SpotLight3D
var torch_sweep := 0.0             ## размах, с которым фонарь шарит по сторонам
var clip := ""
var pose := "stand"                 ## stand, sit или fixed (жесты не трогают позу)
var scared := false
var crumbs := false                 ## идти след в след (узкие двери дома)
var idle_clip := "idle1"
var walk_clip := "walk"
var run_clip := "run"

var _ap: AnimationPlayer
var _pre := "f_"
var _goal := Vector3.ZERO
var _stop := 0.25
var _path: Array = []
var _face: Variant = null
var _step := 0.0
var _v := 0.0
var _model: Node3D
var _stuck := 0.0
var _trail: Array = []


## Общие движения всех людей, загружаются один раз.
static func library() -> AnimationLibrary:
	if _lib == null:
		_lib = load(LIB)
		_speeds = _lib.get_meta("speeds")
	return _lib


func _ready() -> void:
	_pre = "f_" if who in FEMALE else "m_"
	_model = Mats.scene("res://assets/characters/%s/%s.gltf" % [who, who]).instantiate()
	add_child(_model)
	skel = _model.find_children("*", "Skeleton3D", true, false)[0]
	_ap = AnimationPlayer.new()
	_model.add_child(_ap)
	_ap.root_node = NodePath("..")
	var lib := library()
	_ap.add_animation_library("", lib)
	_ap.playback_default_blend_time = 0.35
	tune(_model, who)
	rig = HeadRig.new()
	rig.who = who
	skel.add_child(rig)
	rig.setup()
	var at := BoneAttachment3D.new()
	at.bone_name = "Bip01 Head"
	skel.add_child(at)
	head = Node3D.new()
	at.add_child(head)
	head.position = Vector3(0.05, 0.08, 0)
	play(idle_clip)
	_ap.seek(randf() * 3.0, true)


static func tune(model: Node3D, n_who: String) -> void:
	for m: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		m.layers = 2 | 4
		m.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		for i in m.mesh.get_surface_count():
			var o := m.mesh.surface_get_material(i) as BaseMaterial3D
			if o == null or o.has_meta("tuned"):
				continue
			o.set_meta("tuned", true)
			var n := o.resource_name
			if n.ends_with("_opacity"):
				o.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
				o.alpha_scissor_threshold = 0.35
				o.cull_mode = BaseMaterial3D.CULL_DISABLED
				o.roughness = 0.62
			else:
				o.roughness = maxf(o.roughness, 0.85)
				o.metallic = 0.0
				if n.ends_with("_head") and not n_who.begins_with("mutant"):
					o.rim_enabled = true
					o.rim = 0.18
					o.rim_tint = 0.6


# --- анимации ---

func play(c: String, blend := 0.35, rate := 1.0) -> void:
	var n := _pre + c
	if not _ap.has_animation(n):
		push_error("Нет анимации " + n)
		return
	clip = c
	_ap.play(n, blend, rate)


## Жест говорящего: включается и выключается менеджером сюжета вместе с репликой.
func speak(on: bool, tag := "") -> void:
	if pose == "fixed" or moving or _v > 0.1:
		return
	if pose == "sit":
		play("sit_talk" if on else idle_clip, 0.5)
	elif not on:
		play(idle_clip, 0.5)
	elif tag.contains("laugh"):
		play("laugh", 0.3)
	elif scared:
		play("talk_stress" if who in FEMALE else "talk_nerv", 0.35)
	else:
		play("talk_exc" if tag.contains("excit") or tag.contains("proud") else ["talk1", "talk2"].pick_random(), 0.4)


func mood(is_scared: bool) -> void:
	scared = is_scared
	idle_clip = "idle_nerv" if is_scared else "idle1"
	rig.shiver = 0.6 if is_scared else 0.0
	if clip.begins_with("idle"):
		play(idle_clip, 0.6)


## Присесть и замереть / встать.
func sneak(on: bool) -> void:
	if on:
		pose = "fixed"
		idle_clip = "crouch"
	else:
		pose = "stand"
		idle_clip = "idle_nerv" if scared else "idle1"
	if not moving and _v < 0.1:
		play(idle_clip, 0.6)


func offset_anim(sec: float) -> void:
	_ap.seek(fmod(sec, _ap.current_animation_length), true)


# --- движение ---

func go(to: Vector3, stop := 0.25) -> void:
	_path = [to]
	_stop = stop
	_next()


func go_path(pts: Array, stop := 0.3) -> void:
	_path = pts.duplicate()
	_stop = stop
	_next()


func _next() -> void:
	if _path.is_empty():
		moving = false
		arrived.emit()
		if follow_target == null:
			play(idle_clip)
		return
	_goal = _path.pop_front()
	_face = null
	moving = true


func halt(c := "") -> void:
	_path.clear()
	moving = false
	follow_target = null
	_v = 0.0
	play(c if c != "" else idle_clip)


func follow(t: Node3D, side := 0.9, back := 1.1, base_speed := 1.4) -> void:
	follow_target = t
	_trail.clear()
	follow_offset = Vector2(side, back)
	speed = base_speed
	_path.clear()
	moving = false


func face(p: Vector3) -> void:
	_face = p


func look(t: Node3D, w := 1.0) -> void:
	rig.target = t
	rig.look_weight = w


func place(p: Vector3, yaw := 0.0) -> void:
	position = p
	basis = Basis(Vector3.UP, yaw)      # заодно сбрасывает наклон и масштаб после сиденья
	_v = 0.0


## Повернуться лицом к точке мгновенно (модель смотрит в +Z).
func look_yaw(p: Vector3) -> float:
	return atan2(p.x - global_position.x, p.z - global_position.z)


func _process(dt: float) -> void:
	if dt <= 0.0:
		return
	if follow_target != null and is_instance_valid(follow_target):
		_follow(dt)
		if not crumbs and follow_target is Player:
			_spread((follow_target as Player).npcs, dt)
	elif moving:
		_walk(dt)
	elif _face != null:
		_turn_to(_face, dt, 5.0)
	if ground_lock and world:
		global_position.y = lerpf(global_position.y, world.height(global_position.x, global_position.z), 1.0 - exp(-dt * 14.0))


func _follow(dt: float) -> void:
	var t := follow_target
	if crumbs:
		_follow_trail(dt)
		return
	var f: Vector3 = t.call("heading") if t.has_method("heading") else t.global_basis.z
	var side := Vector3(-f.z, 0, f.x)
	var want := t.global_position - f * follow_offset.y + side * follow_offset.x
	var d := Vector2(want.x - global_position.x, want.z - global_position.z).length()
	var dp := Vector2(t.global_position.x - global_position.x, t.global_position.z - global_position.z).length()
	var ts: float = t.call("flat_speed") if t.has_method("flat_speed") else 0.0
	# ведущий встал или просто оглядывается — не кружить вокруг него
	if dp < 1.0 and ts < 0.8:
		d = 0.0
	if _v < 0.05 and (d < 0.9 or (ts < 0.1 and dp < 2.0)):
		_v = 0.0
		if clip in [walk_clip, run_clip]:
			play(idle_clip)
		_turn_to(t.global_position if ts < 0.1 else global_position + f, dt, 3.0)
		return
	if d < 0.35 or (ts < 0.8 and dp < 1.5):
		_v = move_toward(_v, 0.0, dt * 5.0)
	else:
		var s := clampf(maxf(ts, 0.8) + (d - 1.2) * 0.8, 0.6, 5.2 if can_run else 1.9)
		_v = move_toward(_v, s, dt * 4.0)
	_advance(want, dt)


## Спутники не стоят друг в друге: кто идёт следом, мягко отступает на ширину плеч.
func _spread(others: Array, dt: float) -> void:
	for n: Node3D in others:
		if n == self or not is_instance_valid(n) or not n.visible:
			continue
		var d := global_position - n.global_position
		d.y = 0.0
		var l := d.length()
		if l < 0.72 and l > 0.01:
			global_position += d / l * minf((0.72 - l) * 2.5, 0.6) * dt


## Идёт ровно по следам ведущего, поэтому не срезает углы сквозь стены.
func _follow_trail(dt: float) -> void:
	var tp := follow_target.global_position
	if _trail.is_empty() or (_trail.back() as Vector3).distance_to(tp) > 0.35:
		_trail.append(tp)
	var d := Vector2(tp.x - global_position.x, tp.z - global_position.z).length()
	while _trail.size() > 1 and Vector2(_trail[0].x - global_position.x, _trail[0].z - global_position.z).length() < 0.35:
		_trail.pop_front()
	if d < 1.25 and _trail.size() < 7:
		_v = 0.0
		if clip in [walk_clip, run_clip]:
			play(idle_clip)
		_turn_to(tp, dt, 3.0)
		return
	_v = move_toward(_v, clampf(0.9 + (_trail.size() * 0.35 - 1.2) * 0.9, 0.7, 4.6 if can_run else 1.9), dt * 4.0)
	_advance(_trail[0], dt)


func _walk(dt: float) -> void:
	var d := Vector2(_goal.x - global_position.x, _goal.z - global_position.z).length()
	if d < _stop:
		_next()
		return
	_v = move_toward(_v, speed, dt * 5.0)
	var before := global_position
	_advance(_goal, dt)
	if before.distance_to(global_position) < _v * dt * 0.3:
		_stuck += dt
		if _stuck > 1.2:
			_stuck = 0.0
			global_position = before.move_toward(Vector3(_goal.x, before.y, _goal.z), 0.6)
	else:
		_stuck = 0.0


## Шаг к цели с обходом стволов: ближайшее дерево на пути отклоняет курс вбок.
func _advance(to: Vector3, dt: float) -> void:
	var p := Vector2(global_position.x, global_position.z)
	var dir := (Vector2(to.x, to.z) - p)
	var dist := dir.length()
	dir = dir.normalized()
	if world and world.has_method("trunks_near"):
		for t: Vector3 in world.trunks_near(p):
			var r := Vector2(t.x, t.y) - p
			var ahead := r.dot(dir)
			var rad := t.z + 0.38
			if ahead > -0.1 and ahead < minf(1.9, dist):
				var lat := r.cross(dir)
				if absf(lat) < rad:
					var push := (rad - absf(lat)) / rad
					dir = (dir + Vector2(dir.y, -dir.x) * (-1.0 if lat < 0.0 else 1.0) * -push * 1.6).normalized()
	var step := minf(_v * dt, dist)
	p += dir * step
	if world and world.has_method("trunks_near"):
		for t: Vector3 in world.trunks_near(p):
			var o := p - Vector2(t.x, t.y)
			if o.length() < t.z + 0.22:
				p = Vector2(t.x, t.y) + o.normalized() * (t.z + 0.22)
	global_position.x = p.x
	global_position.z = p.y
	if _v > 0.15 and dist > 0.05:
		_turn_to(global_position + Vector3(dir.x, 0, dir.y), dt, 7.0)
		var c := run_clip if _v > 2.0 else walk_clip
		var base: float = _speeds.get(_pre + c, 1.2)
		if clip != c:
			play(c, 0.25)
		_ap.speed_scale = clampf(_v / maxf(base, 0.3), 0.55, 1.7)
		_step += step
		var stride := 0.68 if c == walk_clip else 1.15
		if _step > stride:
			_step = 0.0
			Sfx.play_at(steps_sound, global_position, step_db + (4.0 if c == run_clip else 0.0), 4.0, 0.1)
	else:
		_ap.speed_scale = 1.0


func _turn_to(p: Vector3, dt: float, k: float) -> void:
	var v := p - global_position
	if Vector2(v.x, v.z).length() < 0.05:
		return
	rotation.y = lerp_angle(rotation.y, atan2(v.x, v.z), 1.0 - exp(-dt * k))
	if not moving and follow_target == null:
		_ap.speed_scale = 1.0


# --- реквизит ---

func give_torch(on := true) -> void:
	if torch == null:
		var at := BoneAttachment3D.new()
		at.bone_name = "Bip01 R Hand"
		skel.add_child(at)
		var m := MeshInstance3D.new()
		m.mesh = Mats.prop_mesh("pastic_torch_6v")
		m.scale = Vector3(0.6, 0.6, 0.6)
		m.position = Vector3(0.08, 0.02, 0)
		at.add_child(m)
		torch = SpotLight3D.new()
		torch.light_color = Color(1.0, 0.93, 0.8)
		torch.spot_range = 16.0
		torch.spot_angle = 27.0
		torch.light_energy = 7.0
		# рисунок-проектор работает только с тенями, а они здесь лишние: край смягчает затухание
		torch.spot_angle_attenuation = 0.7
		torch.light_volumetric_fog_energy = 0.8
		torch.top_level = true
		add_child(torch)
	torch.visible = on


func _physics_process(_dt: float) -> void:
	if torch and torch.visible:
		var f := global_basis.z
		torch.global_position = global_position + Vector3(0, 1.05, 0) + f * 0.35
		var to := global_position + f * 5.0 + Vector3(0, 0.15 + sin(Time.get_ticks_msec() * 0.0021) * 0.15, 0) + global_basis.x * sin(Time.get_ticks_msec() * 0.0013) * torch_sweep
		torch.look_at(to, Vector3.UP)


func cast_shadow(on: bool) -> void:
	for m: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
