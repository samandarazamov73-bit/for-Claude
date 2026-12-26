extends StoryScene
## Сцена 2. Поляна, дрова, истории у костра, шаги за деревьями.


func run() -> void:
	sm.ambience([["amb_night", -12.0], ["amb_wind", -20.0]])
	W.fire.level = 0.0
	W.tent_ours.stage = 0
	W.tent_friends.stage = 0
	W.open = []
	stray = "s2_79"
	glare = {"jasur": "s2_80"}
	W.car.lights(true)
	W.car.screen("nav_arrived")
	var sabina := put("sabina", Vector2(5.6, 5.2), Vector2(2, 2), "idle_look")
	var jasur := put("jasur", Vector2(2.3, 3.9), Vector2(6, 6))
	var anora := put("anora", Vector2(3.9, 2.9), Vector2(7, 6), "idle2")
	P.unmount(v3(Vector2(7.4, 5.4)), 0.75)
	P.glance(v3(Vector2(3.0, 3.4), 1.4), 0.05)
	Hud.fade(0.0, 2.5)
	await wait(3.2)
	Hud.hint("h_move", 8.0)
	await talk("s2_", 1, 6)
	W.car.lights(false)
	W.car.nav_power(false)
	Sfx.play_at("car_door_close", W.car.global_position, -4.0)
	jasur.speed = 1.2
	jasur.go(v3(Vector2(-1.1, -0.9)))
	await talk("s2_", 7, 9)
	# дрова
	Hud.objective("o_wood", "0 / 3")
	Hud.hint("h_light", 7.0)
	dark = "s2_73"
	jasur.go(v3(Vector2(-1.05, -0.55)), 0.2)
	anora.go(v3(Vector2(1.6, -1.6)))
	sabina.go(v3(Vector2(1.5, 1.7)))
	var logs: Array = []
	for q: Array in [[Vector2(-8.3, 4.6), 0.4], [Vector2(-3.6, 9.4), 1.9], [Vector2(-10.2, -0.8), 2.7]]:
		var i := spot(v3(q[0], 0.12), "p_wood", 0.0, 2.4)
		var m := MeshInstance3D.new()
		m.mesh = Mats.prop_mesh("dead_tree_trunk")
		m.scale = Vector3(0.36, 0.36, 0.36)
		m.rotation.y = q[1]
		i.add_child(m)
		logs.append([i, m])
	var got := 0
	remind(["s2_71", "s2_72"], logs.map(func(l: Array) -> Interactable: return l[0]))
	if bot():
		bot().goto([v3(Vector2(-4, 5.5))], logs[1][0])
	while got < 3:
		await stepped
		for l: Array in logs:
			var i: Interactable = l[0]
			if i.done and l[1].visible:
				l[1].visible = false
				got += 1
				Hud.objective("o_wood", "%d / 3" % got)
				remind(["s2_71", "s2_72"], _aim)
				Sfx.play("wood_pickup", -5.0, 0.08)
				if bot():
					for z: Array in logs:
						if not z[0].done:
							bot().goto([], z[0])
		if not jasur.moving and jasur.clip != "crouch_work" and jasur.pose == "stand":
			jasur.pose = "fixed"
			jasur.play("crouch_work", 0.6)
			jasur.face(v3(Vector2.ZERO))
	obj("o_fire")
	var drop := spot(v3(Vector2(0, 0), 0.35), "p_drop", 0.0, 2.6)
	drop.cone = 0.6
	await use(drop, [v3(Vector2(-3, 3.6))], ["s2_74", "s2_72"])
	dark = ""
	Sfx.play("wood_pickup", -2.0)
	await wait(0.6)
	W.fire.burn(1.0, 2.5)
	Sfx.play_at("rustle", W.fire.global_position, -6.0)
	W.tent_friends.stage = 4
	await wait(1.6)
	Dialogue.queue(["s2_10", "s2_11"])
	obj("o_sit")
	jasur.pose = "stand"
	jasur.go(v3(Vector2(-0.55, -2.0)))
	anora.go(v3(Vector2(0.4, -2.0)))
	sabina.go(v3(Vector2(-0.45, 1.95)))
	var seat := spot(v3(Vector2(0.45, 2.4), 0.5), "p_sit", 0.0, 2.6)
	seat.cone = 0.6
	await use(seat, [v3(Vector2(1.2, 3.6))], ["s2_75"])
	await _sit_down()
	await hush()
	await wait(1.0)
	await talk("s2_", 12, 21)
	await wait(2.0)
	Sfx.play_at("owl", v3(Vector2(-22, -16), 8.0), -6.0, 20.0)
	await talk("s2_", 22, 25)
	Sfx.play_at("twig", v3(Vector2(20, -19), 0.3), -4.0, 9.0)
	await talk("s2_", 26, 30)
	await talk("s2_", 31, 42)
	await wait(1.5)
	# шаги
	var far := Node3D.new()
	sm.temp.add_child(far)
	far.position = v3(Vector2(22, -20), 1.4)
	sm.ambience([["amb_deep", -14.0], ["amb_wind", -20.0]], 3.0)
	ghost_steps(Vector2(15, -15), Vector2(23, -21), 9, 0.7, 2.0)
	await wait(2.4)
	for x: Npc in [sabina, jasur, anora]:
		x.set_meta("no_look", true)
		x.look(far)
	await talk("s2_", 43, 45)
	ghost_steps(Vector2(22, -19), Vector2(26, -25), 5, 0.7, 1.0)
	await wait(1.0)
	await talk("s2_", 46, 52)
	# все вместе проверяем
	for x: Npc in [sabina, jasur, anora]:
		x.remove_meta("no_look")
		x.mood(true)
		stand(x)
	P.unmount(v3(Vector2(1.6, 1.5)), -0.75)
	P.npcs = [sabina, jasur, anora]
	P.torch(true)
	jasur.give_torch(true)
	sabina.follow(P, 0.85, 0.9)
	jasur.follow(P, -1.0, 1.5)
	anora.follow(P, 0.2, 2.3)
	obj("o_steps")
	Hud.hint("h_light", 5.0)
	W.open = [1]
	dark = "-"
	var said := false
	var goal := v3(ForestWorld.STEPS)
	if bot():
		bot().goto(trail(1))
	remind(["s2_76", "s2_77"], goal)
	while Vector2(P.global_position.x - goal.x, P.global_position.z - goal.z).length() > 3.0:
		await stepped
		if not said and P.global_position.distance_to(goal) < 21.0:
			said = true
			Dialogue.queue(["s2_53", "s2_54"])
			ghost_steps(Vector2(30, -29), Vector2(44, -40), 8, 0.36, 0.0)
			Sfx.play_at("branch_big", v3(Vector2(34, -32), 1.0), -2.0, 9.0)
	remind([])
	await hush()
	await wait(1.4)
	await talk("s2_", 55, 59)
	obj("o_back")
	await reach(v3(Vector2(2.5, -2.5)), 4.0, trail(1, true), ["s2_78", "s2_77"])
	await wait(0.6)
	finish()


func _sit_down() -> void:
	obj("")
	P.set_mode(Player.Mode.LOCKED)
	await Hud.fade(1.0, 0.45).finished
	var s := Node3D.new()
	sm.temp.add_child(s)
	s.position = v3(Vector2(0.45, 2.35))
	P.torch(false, true)
	P.mount_to(s, Vector3(0, 1.14, 0), 0.0, 1.9, -0.8, 0.9)
	P.pitch = -0.08
	sit("sabina", Vector2(-0.45, 2.35), PI)
	sit("jasur", Vector2(-0.5, -2.42), 0.0, 0.0, "sit_look")
	sit("anora", Vector2(0.35, -2.42), 0.0, 0.0, "sit2")
	await wait(0.3)
	Hud.fade(0.0, 0.8)
