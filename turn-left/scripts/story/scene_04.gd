extends StoryScene
## Сцена 4. Саман ищет друзей один, крик Аноры, нога под старым деревом.


func run() -> void:
	sm.ambience([["amb_deep", -15.0], ["amb_wind", -17.0]])
	W.fire.level = 0.6
	W.open = [0]
	stray = "s4_80"
	dark = "-"
	var sabina := put("sabina", Vector2(-3.0, -0.6), Vector2(-1, 2))
	P.unmount(v3(Vector2(-1.4, 1.6)), 0.6)
	P.glance(sabina.head.global_position, 0.05)
	var F := ForestWorld.FALLEN
	var a := W.fallen_tree.rotation.y
	var n := Vector2(sin(a), cos(a))
	var side := Vector2(cos(a), -sin(a))
	var jasur := sit("jasur", F - n * 0.78 - side * 0.5, a, -0.47)
	jasur.scared = true
	jasur.pose = "fixed"
	jasur.rig.leg_up = 1.0
	jasur.rig.shiver = 0.5
	var anora := put("anora", F - n * 0.75 + side * 0.75, F - n * 0.7 - side)
	anora.mood(true)
	anora.pose = "fixed"
	anora.play("crouch")
	jasur.give_torch(false)
	var lamp := OmniLight3D.new()
	sm.temp.add_child(lamp)
	lamp.position = v3(F - n * 0.4 + side * 1.6, 0.35)
	lamp.light_color = Color(1.0, 0.86, 0.66)
	lamp.omni_range = 6.0
	lamp.light_energy = 1.3
	var tm := MeshInstance3D.new()
	tm.mesh = Mats.prop_mesh("pastic_torch_6v")
	sm.temp.add_child(tm)
	tm.position = v3(F - n * 0.4 + side * 1.7, 0.02)
	Hud.fade(0.0, 1.5)
	await wait(2.0)
	await talk("s4_", 1, 4)
	sabina.go(v3(Vector2(-3.2, -1.6)))
	P.torch(true)
	P.can_run = true
	obj("o_find")
	Hud.hint("h_light", 5.0)
	if bot():
		bot().goto(trail(0) + [v3(F + n * 1.3)])
	var goal := v3(F)
	remind(["s4_71"], goal)
	await until(func() -> bool: return P.global_position.length() > 17.0)
	await say("s4_05")
	remind(["s4_72", "s4_73"], goal)
	await until(func() -> bool: return P.global_position.length() > 26.0)
	Sfx.play_at("branch_big", v3(Vector2(-22, -30), 1.0), -3.0, 10.0)
	await say("s4_06")
	await until(func() -> bool: return P.global_position.length() > 31.0)
	await wait(0.8)
	Sfx.music("tension", -13.0, 2.0)
	obj("o_scream")
	Hud.hint("h_run", 6.0)
	if bot():
		bot().run = true
	P.trauma = 0.5
	await talk("s4_", 7, 9)
	remind(["s4_74", "s4_75"], goal, 10.0)
	await until(func() -> bool: return P.global_position.distance_to(goal) < 3.6)
	remind([])
	if bot():
		bot().run = false
		bot().path.clear()
	obj("")
	await talk("s4_", 10, 16)
	# освободить ногу
	obj("o_free")
	Hud.hint("h_key", 6.0)
	var lift := spot(v3(F + side * -0.4 + n * 0.3, 0.7), "p_lift", 4.5, 3.0)
	lift.cone = 0.5
	lift.began.connect(func() -> void: Sfx.play("grunt", -9.0))
	lift.began.connect(func() -> void: Dialogue.start("s4_17"), CONNECT_ONE_SHOT)
	_lifting(lift)
	await use(lift, [v3(F + n * 1.2)], ["s4_76"])
	Dialogue.start("s4_18")
	obj("")
	W.fallen_tree.rotation.z = 0.045
	P.trauma = 0.6
	await Hud.fade(1.0, 0.18).finished
	jasur.rig.leg_up = 0.0
	put("jasur", F + n * 1.7 - side * 0.7, F + n * 3.0).mood(true)
	put("anora", F + n * 1.5 + side * 0.5, F + n * 1.6 - side).mood(true)
	jasur.walk_clip = "walk_hurt"
	P.teleport(v3(F + n * 3.1), atan2(n.x, n.y))
	W.fallen_tree.rotation.z = 0.0
	Sfx.play_at("thud", goal, 2.0)
	await wait(0.25)
	Hud.fade(0.0, 0.5)
	Sfx.music("", 3.0)
	await hush()
	await talk("s4_", 19, 21)
	obj("o_camp")
	jasur.can_run = false
	jasur.follow(P, -0.9, 1.6)
	anora.follow(jasur, 0.65, 0.2)
	await reach(v3(Vector2(-19, -12)), 4.0, trail(0, true).slice(1, 4), ["s4_78", "s4_79"])
	finish()


func _lifting(l: Interactable) -> void:
	var top := 0.0
	while is_instance_valid(l) and not l.done:
		var dt: float = await stepped
		var h := P.holding()
		top = maxf(top, h)
		if top > 0.25 and h < top - 0.1 and top < 2.0:      # бросил ствол на полпути
			top = 9.0
			Dialogue.start("s4_77")
			Hud.hint("h_key", 5.0)
		W.fallen_tree.rotation.z = lerpf(W.fallen_tree.rotation.z, h * 0.045, 1.0 - exp(-dt * 13.0))
		P.shake = h * 0.35
	P.shake = 0.0
