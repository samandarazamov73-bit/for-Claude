extends StoryScene
## Сцена 7. Спор у разорванной палатки и дорога через ночной лес по следам машины.


func run() -> void:
	for n in ["jasur", "anora"]:
		hide(n)
		Dialogue.bind_head(n, npc(n).head)
	W.tent_friends.collapse()
	W.fire.level = 0.12
	W.open = []
	sm.ambience([["amb_deep", -13.0], ["amb_wind", -16.0]])
	var T := W.tent_friends.global_position
	_marks(T)
	var sabina := put("sabina", Vector2(-3.6, -2.2), Vector2(5, -5))
	sabina.mood(true)
	P.unmount(v3(Vector2(-4.0, -1.0)), -1.6)
	P.glance(v3(Vector2(5, -5.6), 0.8), 0.05)
	P.torch(true, true)
	Hud.fade(0.0, 1.6)
	await wait(1.4)
	sabina.run_clip = "run"
	sabina.speed = 2.6
	sabina.go(T + Vector3(-1.5, 0, 1.1))
	obj("o_look")
	await reach(T, 3.4, [v3(Vector2(0.5, -4.6))], ["s7_71"])
	obj("")
	sabina.pose = "fixed"
	sabina.halt("crouch")
	await wait(0.4)
	await talk("s7_", 1, 2)
	stand(sabina)
	await talk("s7_", 3, 14)
	# идём
	obj("o_track")
	Hud.hint("h_light", 5.0)
	W.open = ["track"]
	stray = "s7_76"
	dark = "s7_75"
	glare = {"sabina": "s3_77"}
	P.speed_mul = 0.7
	sabina.can_run = false
	sabina.walk_clip = "walk_slow"
	sabina.follow(P, 0.7, 0.55)
	sabina.rig.limp = 0.25
	var L := W.curve.get_baked_length()
	if bot():
		bot().goto(track(2.0, L - 4.0))
	_whispers()
	_hurry()
	await until(func() -> bool: return track_s() > 9.0)
	Dialogue.queue(["s7_15"])
	await until(func() -> bool: return track_s() > 30.0)
	Sfx.play_at("scream_far", _near(34.0, 24.0, 9.0), -1.0, 16.0)
	await wait(1.6)
	await talk("s7_", 16, 18)
	await until(func() -> bool: return track_s() > 58.0)
	Sfx.play_at("branch_big", _near(-4.0, -10.0, 1.0), 2.0, 9.0)
	P.trauma = 0.25
	await until(func() -> bool: return track_s() > 76.0)
	await _freeze(sabina)
	await until(func() -> bool: return track_s() > 108.0)
	var sob := Sfx.loop("sob", sabina.head, -9.0, 4.0, 3.0)
	sabina.rig.limp = 0.75
	await wait(6.0)
	await talk("s7_", 21, 22)
	await until(func() -> bool: return track_s() > 138.0)
	Sfx.play_at("giggle", _near(16.0, -13.0, 2.0), -7.0, 9.0)
	P.flicker(5)
	await wait(4.0)
	await talk("s7_", 23, 24)
	Sfx.volume(sob, -24.0, 5.0)
	sabina.rig.limp = 0.3
	await until(func() -> bool: return track_s() > 172.0)
	Sfx.play_at("reverse_breath", _near(8.0, 9.0, 2.0), -3.0, 8.0)
	await until(func() -> bool: return track_s() > 192.0)
	Sfx.stop(sob, 1.0)
	await say("s7_25")
	await wait(0.6)
	finish()


func _hurry() -> void:
	remind(["s7_74", "s7_72", "s7_73"], along(W.curve.get_baked_length()))


## Точка рядом с колеёй: вперёд на ds, вбок на side.
func _near(ds: float, side: float, up: float) -> Vector3:
	var s := clampf(track_s() + ds, 0.0, W.curve.get_baked_length())
	var p := W.curve.sample_baked(s)
	var q := W.curve.sample_baked(minf(s + 1.0, W.curve.get_baked_length()))
	var t := (q - W.curve.sample_baked(maxf(s - 1.0, 0.0))).normalized()
	return v3(p + Vector2(-t.y, t.x) * side, up)


func _whispers() -> void:
	var bag := ["owl_far", "twig", "rustle", "wolf", "reverse_breath", "branch_big", "crow"]
	while not over:
		await wait(randf_range(7.0, 13.0))
		if Dialogue.busy():
			continue
		var a := randf() * TAU
		Sfx.play_at(bag.pick_random(), P.global_position + Vector3(cos(a), 0.2, sin(a)) * randf_range(9.0, 22.0), -7.0, 9.0, 0.12)


## «Стой. Замри»: кто-то большой переходит колею впереди.
func _freeze(sabina: Npc) -> void:
	if bot():
		bot().goto([])
	remind([])
	Dialogue.start("s7_19")
	Sfx.play("sub_drop", -8.0)
	obj("o_freeze")
	Hud.hint("h_still", 8.0)
	P.torch(false)
	P.can_light = false
	var s := track_s()
	var c := W.curve.sample_baked(s + 21.0)
	var t := (W.curve.sample_baked(s + 22.0) - W.curve.sample_baked(s + 20.0)).normalized()
	var r := Vector2(-t.y, t.x)
	var m := mutant("mutant_c", c + r * 12.0, c)
	m.voice = false
	m.speed = 1.15
	m.go(v3(c - r * 14.0), 0.4)
	Sfx.loop("breath_monster", m.head, -5.0, 1.0, 5.0)
	var still := 0.0
	var e := 0.0
	var told := false
	while m.moving or still < 2.0:
		var dt: float = await stepped
		e += dt
		if P.flat_speed() < 0.2:
			still += dt
		else:
			still = 0.0
			if m.moving and fmod(e, 1.5) < dt:
				Sfx.play_at("growl", m.head.global_position, 0.0, 9.0)
				if not told and e > 2.5:
					told = true
					Dialogue.start("s7_77")
		if e > 32.0:
			break
	hide("mutant_c")
	Sfx.play_at("branch_big", v3(c - r * 20.0), -5.0, 9.0)
	await wait(1.5)
	await say("s7_20")
	P.can_light = true
	P.torch(true)
	obj("o_track")
	_hurry()
	sabina.rig.shiver = 0.9
	if bot():
		bot().goto(track(track_s(), W.curve.get_baked_length() - 4.0))


## Кровь и следы волочения от палатки к колее.
func _marks(T: Vector3) -> void:
	var k := MeshKit.new()
	for q: Array in [["blood_splat_1", 0.9, 0.9, 1.5, 0.9, 0.3], ["blood_pool_1", -0.6, 1.2, 1.2, 0.95, 1.2], ["blood_drag", -1.4, -0.9, 2.2, 0.8, 0.9], ["blood_drag", -2.6, -2.2, 2.2, 0.75, 0.75], ["blood_splat_2", -3.6, -3.4, 1.4, 0.8, 0.0]]:
		var p := Vector2(T.x + q[1], T.z + q[2])
		k.decal(Mats.blood(q[0], q[4], 0.9), v3(p, 0.05), Vector2(q[3], q[3]), Vector3.UP, q[5])
	k.commit(sm.temp, 1, false)
