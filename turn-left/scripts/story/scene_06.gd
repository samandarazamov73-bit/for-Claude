extends StoryScene
## Сцена 6. Ночь в палатке: три тени на ткани, нападение, «тихо, тихо, тихо».

const DIR := Vector3(1.0, 0.0, -0.08)

var C := Vector3.ZERO
var lamp: SpotLight3D
var ms: Array = []
var dome: MeshInstance3D


func run() -> void:
	C = W.tent_ours.global_position
	W.fire.level = 0.0
	W.env.fog(0.6, 0.1)
	hide("jasur")
	hide("anora")
	var bed := Node3D.new()
	sm.temp.add_child(bed)
	bed.position = C
	var face := atan2(-DIR.x, -DIR.z)
	P.mount_to(bed, Vector3(-0.5, 0.42, 0.18), face, 1.25, -0.45, 0.95)
	P.pitch = 0.18
	P.breath_amp = 0.5
	_interior()
	var sabina := put("sabina", Vector2(C.x, C.z), Vector2(C.x, C.z + 1))
	sabina.pose = "fixed"
	sabina.ground_lock = false
	# внешний свет — лампа на их пикапе, тени на ткани настоящие
	lamp = SpotLight3D.new()
	sm.temp.add_child(lamp)
	lamp.position = C + DIR * 9.5 + Vector3(0, 3.1, 0)
	lamp.look_at(C + Vector3(0, 0.9, 0))
	lamp.spot_range = 16.0
	lamp.spot_angle = 24.0
	lamp.light_color = Color(1.0, 0.8, 0.52)
	lamp.light_energy = 0.0
	lamp.shadow_enabled = true
	lamp.shadow_blur = 0.7
	lamp.light_volumetric_fog_energy = 0.4
	for q: Array in [["mutant_a", -5.0, 4.2], ["mutant_b", -6.4, 3.7], ["mutant_c", -7.4, 4.6]]:
		var m := mutant(q[0], _p(q[2], q[1]), _p(q[2], 0.0))
		m.voice = false
		m.visible = false
		ms.append(m)
	if stage == 0:
		await _asleep(sabina)
	await _attack(sabina)


## Точка снаружи: d — от палатки к лампе, s — вбок.
func _p(d: float, s: float) -> Vector2:
	return Vector2(C.x + DIR.x * d - DIR.z * s, C.z + DIR.z * d + DIR.x * s)


func _interior() -> void:
	var k := MeshKit.new()
	k.box(Mats.pbr("dirty_carpet", 0.9, Color(0.35, 0.4, 0.5)), C + Vector3(0, 0.05, 0), Vector3(2.9, 0.07, 2.9), Basis(), false)
	k.commit(sm.temp, 1, false)
	for q: Array in [[Vector3(0.5, 0.14, -0.66), Color(0.32, 0.12, 0.1)], [Vector3(0.62, 0.1, 0.18), Color(0.1, 0.15, 0.22)]]:
		var m := MeshInstance3D.new()
		var s := CapsuleMesh.new()
		s.radius = 0.29
		s.height = 1.55
		s.material = Mats.flat(q[1], 0.85)
		m.mesh = s
		m.rotation = Vector3(0, 0, PI / 2)
		m.scale = Vector3(0.62, 1.0, 1.0)
		m.position = C + q[0]
		sm.temp.add_child(m)
	W.tent_ours.solid(false)
	W.tent_ours.visible = false
	dome = Tent.dome(1.62, 1.32, Color(0.36, 0.37, 0.34))
	dome.position = C
	sm.temp.add_child(dome)


func _shake(v: float) -> void:
	(dome.mesh.surface_get_material(0) as ShaderMaterial).set_shader_parameter("flap", v)


func _lie(sabina: Npc) -> void:
	sabina.play("idle1", 0.0)
	sabina.rig.asleep = true
	sabina.rig.target = null
	sabina.set_meta("no_look", true)
	sabina.global_transform = Transform3D(Basis(Vector3(0, 0, -1), Vector3(-1, 0, 0), Vector3(0, 1, 0)), C + Vector3(1.06, 0.13, -0.62))


func _asleep(sabina: Npc) -> void:
	_lie(sabina)
	sabina.rig.asleep = false
	sm.ambience([["amb_night", -16.0], ["amb_wind", -22.0]])
	Sfx.muffle(2600.0, 0.1)
	P.glance(C + Vector3(-0.5, 0.35, -0.7), 0.05)
	Hud.fade(0.0, 2.0)
	await wait(3.0)
	await talk("s6_", 1, 3)
	sabina.rig.asleep = true
	await wait(1.0)
	await _lids(0.0, 1.0, 1.8)
	Hud.fade(1.0, 0.8)
	await wait(1.2)
	Hud.center_text("night", 2.0)
	await wait(3.4)
	P.glance(C + DIR + Vector3(0, 0.75, 0), 0.05)
	sm.ambience([["amb_deep", -14.0], ["amb_wind", -20.0]])
	Hud.eyelids(1.0)
	Hud.fade(0.0, 0.1)
	Sfx.play_at("twig", v3(_p(7.0, -4.0), 0.3), 0.0, 6.0)
	await wait(1.4)
	await _lids(1.0, 0.35, 1.0)
	await _lids(0.35, 0.8, 0.5)
	await _lids(0.8, 0.0, 0.9)
	await wait(3.0)
	Sfx.play_at("owl_far", v3(Vector2(20, 10), 8.0), -8.0, 18.0)
	await wait(6.0)
	Sfx.play_at("twig", v3(_p(6.0, -5.0), 0.3), 0.0, 6.0)
	await wait(5.0)
	ghost_steps(_p(9.0, -7.0), _p(6.0, -4.0), 5, 1.05, -8.0)
	await wait(9.0)
	# обходят палатку сзади
	ghost_steps(_p(-3.4, -3.0), _p(-3.2, 3.2), 7, 1.0, -4.0)
	await wait(9.5)
	Sfx.play_at("reverse_breath", v3(_p(-2.0, 0.4), 0.8), -6.0, 4.0)
	await wait(4.0)
	ghost_steps(_p(4.0, 5.0), _p(6.0, 1.0), 5, 0.95, -4.0)
	await wait(5.5)


func _lids(a: float, b: float, t: float) -> void:
	var e := 0.0
	while e < t:
		e += await stepped
		Hud.eyelids(lerpf(a, b, smoothstep(0.0, 1.0, e / t)))


func _attack(sabina: Npc) -> void:
	checkpoint = 0
	Hud.fade(0.0, 0.6)
	if stage > 0:
		Sfx.muffle(2600.0, 0.1)
		_lie(sabina)
		P.glance(C + DIR + Vector3(0, 0.75, 0), 0.05)
	sm.ambience([["amb_deep", -11.0], ["amb_wind", -22.0]])
	var idle := Sfx.loop("truck_idle", lamp, -13.0, 2.0, 7.0)
	create_tween().tween_property(lamp, "light_energy", 48.0, 1.2)
	await wait(1.6)
	Dialogue.start("s6_04")
	if stage == 0:
		# три тени проходят по ткани одна за другой
		for i in 3:
			var m: Mutant = ms[i]
			m.visible = true
			m.speed = [0.8, 0.7, 0.75][i]
			m.go_path([_v(4.0 - i * 0.15, [0.8, 0.0, -0.8][i])], 0.15)
			await wait(3.4)
		await hush()
		await wait(7.0)
		Sfx.play_at("growl", ms[0].head.global_position, -2.0, 5.0)
		await wait(2.4)
		# один подходит вплотную
		ms[0].go(_v(2.3, 0.3), 0.15)
		await wait(3.2)
		Sfx.loop("breath_monster", ms[0].head, -6.0, 1.0, 3.0)
		_shake(0.4)
		Sfx.play_at("cloth", C + DIR, -4.0, 4.0)
		await wait(2.6)
		_shake(0.0)
		ms[0].go(_v(4.2, 0.9), 0.2)
		await wait(2.8)
	else:
		for i in 3:
			ms[i].visible = true
			ms[i].place(_v(4.0, [0.8, 0.0, -0.8][i]), 0.0)
	checkpoint = 1
	# палатка друзей
	var FT := W.tent_friends.global_position
	for i in 3:
		ms[i].speed = 1.6
		ms[i].go(_v(5.2 + i * 0.3, [1.3, 0.1, -1.2][i]), 0.2)
	await wait(1.6)
	Sfx.play_at("tent_tear", FT, 4.0, 9.0)
	Dialogue.queue(["s6_05"])
	await wait(1.3)
	W.tent_friends.collapse()
	Sfx.play_at("tent_tear", FT, 5.0, 9.0)
	Sfx.play_at("cloth", FT, 2.0, 8.0)
	Sfx.play("sting_2", -9.0)
	P.trauma = 0.7
	_ghost_voice("anora", FT)
	_ghost_voice("jasur", FT)
	_brawl()
	await talk("s6_", 6, 7)
	# Сабина просыпается
	_wake(sabina)
	Sfx.play_at("gasp_f", sabina.head.global_position, -2.0, 4.0)
	obj("o_calm")
	P.glance(C + Vector3(-0.1, 0.85, -0.66), 0.5)
	Dialogue.start("s6_08")
	await wait(1.4)
	ms[1].go(_v(2.4, -0.5), 0.15)
	Dialogue.stop()
	Sfx.play("breath_panic", -60.0)
	var br := Sfx.loop("breath_panic", sabina.head, -7.0, 0.3, 3.0)
	var ok := await calm_hold(28.0, ["s6_09", "s6_10", "s6_11"], 0.52, [[4.5, 0.12], [10.0, 0.16], [16.5, 0.14], [22.5, 0.12]], true, "h_calm", "s6_71")
	if not ok:
		Dialogue.start("s6_16")
		Sfx.stop(br, 0.3)
		_shake(1.0)
		Sfx.play_at("tent_tear", C + DIR, 6.0, 6.0)
		await wait(1.3)
		fail("fail_heard")
		return
	obj("")
	Sfx.volume(br, -18.0, 2.0)
	ms[1].go(_v(6.0, -2.0), 0.3)
	await say("s6_12")
	Dialogue.start("s6_13")
	for i in 3:
		ms[i].go(_v(8.8, -5.0 - i), 0.3)
	await hush()
	# увозят
	Sfx.play_at("car_door_muffled", lamp.global_position, 4.0, 9.0)
	await wait(1.0)
	Sfx.play_at("car_door_muffled", lamp.global_position, 4.0, 9.0)
	await wait(1.2)
	Sfx.play_at("truck_start", lamp.global_position, 3.0, 10.0)
	Sfx.play_at("mutant_laugh", lamp.global_position, -2.0, 9.0)
	await wait(1.4)
	Sfx.stop(idle, 1.0)
	var go_ := Sfx.loop("truck_drive", lamp, 1.0, 0.8, 10.0)
	for m: Mutant in ms:
		m.visible = false
	var tw := create_tween().set_parallel()
	tw.tween_property(lamp, "position", v3(Vector2(3, -14), 2.6), 3.6).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(lamp, "light_energy", 0.0, 3.0)
	await wait(3.7)
	var tw2 := create_tween()
	tw2.tween_property(lamp, "position", v3(Vector2(3, -90), 2.0), 9.0)
	Sfx.volume(go_, -30.0, 9.0)
	Sfx.play_at("scream_far", v3(Vector2(0, -50), 1.5), 0.0, 14.0)
	# тишина после них страшнее шума
	await wait(13.0)
	Sfx.play_at("cloth", C + DIR, -10.0, 4.0)
	await wait(3.0)
	await talk("s6_", 14, 15)
	await wait(5.0)
	Hud.fade(1.0, 2.0)
	await wait(2.4)
	Sfx.muffle(20000.0, 0.5)
	P.breath_amp = 1.0
	finish()


func _v(d: float, s: float) -> Vector3:
	return v3(_p(d, s))


func _wake(sabina: Npc) -> void:
	sabina.remove_meta("no_look")
	sabina.rig.asleep = false
	sabina.mood(true)
	sabina.rig.shiver = 1.0
	sabina.play("crouch", 0.0)
	sabina.global_transform = Transform3D(Basis(), C + Vector3(-0.02, -0.16, -0.72))
	sabina.rotation.y = atan2(-0.5, 0.9)
	sabina.look(P.cam)


## Голоса друзей звучат от их палатки: сами они за двумя слоями ткани.
func _ghost_voice(n: String, at: Vector3) -> void:
	var p := Node3D.new()
	sm.temp.add_child(p)
	p.position = at + Vector3(0, 0.8, 0)
	Dialogue.bind_head(n, p)


func _brawl() -> void:
	for i in 9:
		var at := W.tent_friends.global_position + Vector3(randf_range(-1, 1), 0.6, randf_range(-1, 1))
		Sfx.play_at(["thud", "cloth", "grunt", "gore", "branch_big"].pick_random(), at, 0.0, 8.0)
		await wait(randf_range(1.2, 2.8))
