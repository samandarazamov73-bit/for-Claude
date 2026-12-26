extends StoryScene
## Сцена 5. Лагерь пуст, Сабина пугает из-за спины.


func run() -> void:
	sm.ambience([["amb_deep", -13.0], ["amb_wind", -17.0]])
	W.fire.level = 0.55
	W.open = [0]
	stray = "s5_71"
	dark = "-"
	glare = {"jasur": "s2_80"}
	var sabina := npc("sabina")
	hide("sabina")
	P.unmount(v3(Vector2(-15, -9.6)), -2.1)
	P.glance(v3(Vector2(-3, -2), 1.3), 0.05)
	P.torch(true, true)
	var jasur := put("jasur", Vector2(-16.8, -10.0), Vector2(-3, -2))
	var anora := put("anora", Vector2(-16.2, -11.0), Vector2(-3, -2))
	jasur.walk_clip = "walk_hurt"
	jasur.can_run = false
	jasur.follow(P, -1.0, 1.5)
	anora.follow(P, 0.9, 1.7)
	Hud.fade(0.0, 1.2)
	obj("o_camp")
	Dialogue.queue(["s5_01"])
	await reach(v3(Vector2(-2.6, -1.4)), 3.0, [v3(Vector2(-7.5, -6.8))], ["s5_71", "s4_79"])
	W.open = []
	stray = ""
	await hush()
	await talk("s5_", 2, 4)
	obj("o_sabina")
	var t := spot(W.tent_ours.global_position + Vector3(0.4, 0.8, 0.4), "p_check", 0.0, 3.0)
	t.cone = 0.5
	await use(t, [v3(Vector2(-3.6, -2.0))], ["s5_72"])
	Sfx.play_at("zipper", t.global_position, -4.0)
	for x: Npc in [jasur, anora]:
		x.mood(true)
	await wait(0.6)
	await talk("s5_", 5, 6)
	Sfx.play("heartbeat", -8.0)
	await wait(1.6)
	Sfx.play_at("twig", P.global_position - P.heading() * 3.0, -4.0, 5.0)
	var call_ := spot(v3(Vector2(0.4, 0.4), 1.4), "p_call", 0.0, 12.0)
	call_.cone = -1.0
	if bot():
		bot().goto([], call_)
	await until(func() -> bool: return call_.done, 7.0)
	call_.queue_free()
	if bot():
		bot().look = null
	await say("s5_07")
	sm.ambience([], 0.6)
	await wait(2.6)
	# БУ
	var f := P.heading()
	var at := P.global_position - f * 0.85
	sabina = put("sabina", Vector2(at.x, at.z), Vector2(P.global_position.x, P.global_position.z))
	sabina.pose = "fixed"
	P.set_mode(Player.Mode.LOCKED)
	Sfx.play("sting_1", -1.0)
	P.trauma = 1.0
	P.torch(true, true)
	obj("")
	sabina.play("talk_exc", 0.0, 1.6)
	Dialogue.start("s5_08")
	P.glance(at + Vector3(0, 1.55, 0), 0.2)
	await wait(1.1)
	Dialogue.queue(["s5_09"])
	sabina.play("laugh", 0.25)
	for x: Npc in [jasur, anora]:
		x.halt()
		x.scared = false
		x.idle_clip = "idle_angry" if x.who == "jasur" else "idle_nerv"
	sm.ambience([["amb_night", -13.0], ["amb_wind", -19.0]], 4.0)
	await wait(1.4)
	P.set_mode(Player.Mode.FREE)
	await hush()
	sabina.pose = "stand"
	stray = "s2_79"
	await talk("s5_", 10, 15)
	await wait(0.6)
	await say("s5_16")
	jasur.speed = 0.8
	jasur.go(v3(Vector2(4.2, -4.2)))
	await say("s5_17")
	anora.speed = 1.1
	anora.go(v3(Vector2(4.6, -3.9)))
	await say("s5_18")
	W.fire.burn(0.25, 14.0)
	sabina.go(W.tent_ours.global_position + Vector3(1.5, 0, 0.6))
	obj("o_sleep")
	var bed := spot(W.tent_ours.global_position + Vector3(0.5, 0.7, 0.4), "p_sleep", 0.0, 3.0)
	bed.cone = 0.5
	await use(bed, [v3(Vector2(-3.2, -2.2))], ["s5_73", "s5_74"])
	Sfx.play("zipper", -6.0)
	finish()
