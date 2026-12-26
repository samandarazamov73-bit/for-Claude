extends StoryScene
## Сцена 3. Друзья уходят «смотреть звёзды», палатка-бегемот, разговор у огня.

var _let_go := false                ## уже просила не отпускать


func run() -> void:
	sm.ambience([["amb_night", -12.0], ["amb_wind", -21.0]])
	W.fire.level = 1.0
	W.open = []
	stray = "s3_76"
	glare = {"sabina": "s3_77", "jasur": "s2_80"}
	W.tent_ours.stage = 0
	var sabina := put("sabina", Vector2(-2.6, 0.6), Vector2(1.5, 0))
	var jasur := put("jasur", Vector2(1.9, -0.6), Vector2(-1.5, 1.5))
	var anora := put("anora", Vector2(2.6, 0.5), Vector2(-1.5, 1.5), "idle2")
	P.unmount(v3(Vector2(-1.9, 1.9)), 0.0)
	P.glance(v3(Vector2(2.2, 0), 1.5), 0.05)
	Hud.fade(0.0, 1.8)
	await wait(2.4)
	await talk("s3_", 1, 7)
	jasur.give_torch(true)
	for x: Npc in [jasur, anora]:
		x.speed = 1.15
	jasur.go_path([v3(Vector2(1.8, -3.6)), v3(Vector2(-3, -7.4))] + trail(0).slice(1, 4))
	anora.go_path([v3(Vector2(2.6, -3.0)), v3(Vector2(-2.2, -6.8))] + trail(0).slice(1, 4))
	await wait(3.0)
	await say(["s3_08", "s3_09"])
	obj("o_tent")
	Hud.hint("h_key", 8.0)
	var c := W.tent_ours.global_position
	sabina.speed = 1.3
	sabina.go(c + Vector3(1.5, 0, 0.9))
	var steps := [["p_tent1", [10, 13], "cloth"], ["p_tent2", [14, 16], "metal_hit"], ["p_tent3", [], "cloth"], ["p_tent4", [17, 23], "hammer"]]
	for i in 4:
		var s := spot(c + Vector3(0.75, 0.55, 0.65), steps[i][0], 5.0, 3.0)
		s.cone = 0.55
		_work(s, steps[i][2])
		if i == 1:
			sabina.play("crouch", 0.6)
		await use(s, [c + Vector3(2.2, 0, 1.9)] if i == 0 else [], ["s3_73", "s3_71"] if i == 3 else ["s3_71", "s3_73"])
		s.queue_free()
		W.tent_ours.stage = i + 1
		Sfx.play_at("zipper" if i == 3 else "cloth", c, -3.0)
		sabina.play(["idle_look", "idle2", "idle1", "idle1"][i], 0.5)
		if not steps[i][1].is_empty():
			await talk("s3_", steps[i][1][0], steps[i][1][1])
		await wait(0.8)
	hide("jasur")
	hide("anora")
	# разговор у костра
	obj("o_talk")
	Dialogue.stop()
	sabina.go(v3(Vector2(-0.45, 1.9)))
	var seat := spot(v3(Vector2(0.45, 2.4), 0.5), "p_sit", 0.0, 2.6)
	seat.cone = 0.6
	await use(seat, [v3(Vector2(-2.6, 0.5)), v3(Vector2(-2.6, 3.4)), v3(Vector2(0.8, 3.7))], ["s3_74", "s3_75"])
	obj("")
	P.set_mode(Player.Mode.LOCKED)
	await Hud.fade(1.0, 0.45).finished
	var n := Node3D.new()
	sm.temp.add_child(n)
	n.position = v3(Vector2(0.45, 2.35))
	P.torch(false, true)
	P.mount_to(n, Vector3(0, 1.14, 0), 0.15, 1.9, -0.8, 0.9)
	sit("sabina", Vector2(-0.4, 2.35), PI - 0.25, 0.0, "sit_hair")
	await wait(0.3)
	Hud.fade(0.0, 0.9)
	await wait(5.0)
	await talk("s3_", 24, 27)
	await wait(2.5)
	await talk("s3_", 28, 33)
	Sfx.play_at("owl_far", v3(Vector2(30, 20), 9.0), -4.0, 25.0)
	await wait(5.0)
	sabina.idle_clip = "sit2"
	await talk("s3_", 34, 36)
	W.fire.burn(0.5, 10.0)
	await wait(9.0)
	# костёр прогорает, а друзей всё нет
	Sfx.play_at("twig", v3(Vector2(-14, -12), 0.4), -6.0, 9.0)
	await wait(9.0)
	sm.ambience([["amb_deep", -15.0], ["amb_wind", -18.0]], 4.0)
	await talk("s3_", 37, 44)
	await wait(0.8)
	finish()


## Возня с тканью и железками, пока игрок держит E. Бросает на полпути — Сабина просит не отпускать.
func _work(s: Interactable, snd: String) -> void:
	while is_instance_valid(s) and not s.done:
		var h := P.holding()
		if h > 0.0:
			Sfx.play_at(snd, s.global_position, -7.0, 5.0, 0.12)
			W.tent_ours.shake(0.7)
		await wait(0.62 if snd == "hammer" else 0.95)
		W.tent_ours.shake(0.0)
		if not _let_go and is_instance_valid(s) and not s.done and h > 0.25 and P.holding() < h and not Dialogue.busy():
			_let_go = true
			Dialogue.queue(["s3_72"])
			Hud.hint("h_key", 5.0)
