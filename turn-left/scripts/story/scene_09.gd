extends StoryScene
## Сцена 9. Пять комнат, чужие вещи, навигаторы и последняя комната. Выбор оружия.

var sabina: Npc


func run() -> void:
	var H := W.house
	sm.ambience([["amb_house", -9.0]])
	Sfx.muffle(7000.0, 0.5)
	W.env.indoor(true, 0.1)
	Sfx.loop("drip", H.marks.drip, -6.0, 1.0, 2.6)
	var fl := Node3D.new()
	sm.temp.add_child(fl)
	fl.position = H.marks.flies.global_position
	Sfx.loop("flies", fl, -5.0, 1.0, 2.2)
	H.front.swing(-105.0, 0.01, "")
	P.unmount(_h(-4.0, 4.4), 0.0)
	P.torch(true, true)
	sabina = put("sabina", Vector2(6.1, -211.6), Vector2(6, -216))
	sabina.mood(true)
	sabina.world = null
	sabina.ground_lock = false
	sabina.position.y = _h(0, 0).y
	sabina.steps_sound = "step_wood"
	sabina.walk_clip = "walk_slow"
	sabina.crumbs = true
	sabina.can_run = false
	sabina.follow(P)
	Hud.fade(0.0, 1.4)
	await wait(1.5)
	H.front.swing(0.0, 2.6)
	obj("o_search")
	await talk("s9_", 1, 2)
	await _look("shoes", ["s9_05"], [_h(-4.3, 3.0)], ["s9_72", "s9_71"])
	# чужое, что можно рассмотреть без спешки
	for q: Array in [
			["s9_84", _h(6.4, 1.6) + Vector3(0, 0.9, 0), "flies"],              # печь
			["s9_85", _h(-0.55, 4.4) + Vector3(0, 1.2, 0), "metal_scrape"],     # вешалка
			["s9_86", _h(6.3, -3.6) + Vector3(0, 0.6, 0), "cloth"],             # кровать
			["s9_87", _h(2.0, 0.55) + Vector3(0, 1.1, 0), "nav_glitch"],        # телевизор
			["s9_88", _h(6.6, -0.7) + Vector3(0, 1.3, 0), "wood_pickup"]]:      # полка с книгами
		var x := _inside(q[1], "p_check", 1.9, 0.86)
		x.used.connect(func() -> void:
			Sfx.play_at(q[2], x.global_position, -8.0, 3.0)
			Dialogue.queue([q[0]]))
	_creaks()
	await say("s9_03")
	# кухня
	await reach(_h(0.4, 2.6), 1.6, [_h(-2.0, 2.65), _h(-0.4, 2.6)], ["s9_73", "s9_71"])
	P.glance(_h(3.0, 3.6) + Vector3(0, 0.05, 0), 0.9)
	await say("s9_04")
	await wait(4.0)
	Sfx.play_at("metal_scrape", _h(5.0, -3.0), -9.0, 5.0)
	await _look("table", ["s9_11"], [_h(2.2, 2.3)], ["s9_74", "s9_71"])
	# жилая
	await _look("photo", ["s9_12"], [_h(4.9, 2.1), _h(5.0, 0.4), _h(3.2, -1.0), _h(2.3, -1.0)], ["s9_75", "s9_71"])
	# наверху или снаружи кто-то проходит — и стихает
	ghost_steps(Vector2(13.0, -210.0), Vector2(17.8, -219.0), 7, 0.8, -5.0)
	await wait(6.5)
	Sfx.play_at("floor_creak", _h(6.0, 2.6), 0.0, 4.0)
	await wait(1.6)
	# мастерская
	await _look("navs", ["s9_06"], [_h(2.2, -3.4), _h(0.4, -3.4)], ["s9_76", "s9_71"])
	await wait(1.2)
	H.live_nav(true)
	Sfx.play("nav_glitch", -2.0)
	P.trauma = 0.6
	Dialogue.bind_head("nav", H.marks.live_nav)
	Dialogue.start("s9_07")
	await hush()
	Dialogue.start("s9_08")
	await use(_inside(H.marks.live_nav.global_position, "p_phone", 2.6, 0.6), [], ["s9_77"])
	H.live_nav(false)
	Dialogue.bind_head("nav", null)
	Sfx.play("ui_click", -4.0)
	await hush()
	await talk("s9_", 9, 10)
	# последняя комната
	var d := _inside(H.pos("last_door"), "p_open", 2.2, 0.6)
	await use(d, [_h(-1.4, -2.4), _h(-2.1, -0.3)], ["s9_78", "s9_71"])
	Sfx.play_at("door_locked", H.pos("last_door"), 2.0, 4.0)
	P.trauma = 0.15
	await wait(0.8)
	await talk("s9_", 30, 31)
	await _key()
	d = _inside(H.pos("last_door"), "p_open", 2.2, 0.6, 1.6)
	Dialogue.queue(["s9_13"])
	await use(d, [_h(2.9, -2.4), _h(2.2, -3.4), _h(0.4, -3.4), _h(-1.4, -2.4), _h(-2.1, -0.3)], ["s9_80", "s9_78"])
	Sfx.play_at("lock_open", H.pos("last_door"), 0.0, 4.0)
	H.padlock.visible = false
	obj("o_search")
	await wait(0.7)
	H.last_door.swing(100.0, 2.4)
	Sfx.play_at("door_creak", H.pos("last_door"), 2.0, 5.0)
	sabina.halt("idle_nerv")
	if bot():
		bot().goto([_h(-3.6, -0.3), _h(-4.6, -1.6)])
	remind(["s9_81"], _h(-4.6, -1.6))
	await until(func() -> bool:
		var v := H.pos("heads") - P.eye()
		return P.global_position.x < H.global_position.x - 3.35 and (v.length() < 3.3 or -P.rig.global_basis.z.dot(v.normalized()) > 0.86))
	remind([])
	await _heads()
	await _weapon()


## Ключ висит у кровати. Пока его ищут, по крыльцу кто-то проходит и дёргает ручку.
func _key() -> void:
	var H := W.house
	obj("o_key")
	await use(_inside(H.pos("key"), "p_take_key", 2.3, 0.8), [_h(-1.4, -2.4), _h(0.4, -3.4), _h(2.2, -3.4), _h(4.4, -1.6)], ["s9_79", "s9_71"])
	H.key.visible = false
	Sfx.play("pickup", -6.0)
	await say("s9_32")
	var c := H.global_position
	ghost_steps(Vector2(c.x + 1.0, c.z + 7.2), Vector2(c.x - 4.0, c.z + 5.8), 7, 0.75, -1.0)
	await wait(2.4)
	await say("s9_33")
	P.glance(H.pos("front"), 0.6)
	var tw := create_tween()
	tw.tween_property(H, "dim", 0.25, 0.5)
	tw.tween_interval(6.0)
	tw.tween_property(H, "dim", 1.0, 2.5)
	await wait(1.6)
	Sfx.play_at("door_locked", H.pos("front"), 5.0, 9.0)
	Sfx.play("heartbeat", -6.0)
	P.trauma = 0.35
	await wait(2.2)
	Sfx.play_at("door_locked", H.pos("front"), 7.0, 9.0)
	await wait(2.0)
	ghost_steps(Vector2(c.x - 4.0, c.z + 5.8), Vector2(c.x - 9.5, c.z + 9.0), 7, 0.75, -4.0)
	await say("s9_34")
	obj("o_lastdoor")


func _h(x: float, z: float) -> Vector3:
	return W.house.global_position + Vector3(x, House.FLOOR, z)


## Точка действия в доме: сквозь стену до неё не дотянуться.
func _inside(pos: Vector3, key: String, r: float, cone: float, hold := 0.0) -> Interactable:
	var i := spot(pos, key, hold, r)
	i.cone = cone
	i.walls = true
	return i


func _look(m: String, lines: Array, path: Array, ask: Array) -> void:
	await use(_inside(W.house.pos(m), "p_check", 2.3, 0.72), path, ask)
	P.glance(W.house.pos(m) - Vector3(0, 0.25, 0), 0.7)
	await wait(0.5)
	await say(lines)


func _creaks() -> void:
	while not over:
		await wait(randf_range(11.0, 19.0))
		if not Dialogue.busy():
			Sfx.play_at(["floor_creak", "door_creak", "metal_scrape", "thud"].pick_random(), _h(randf_range(-6, 6), randf_range(-4, 4)), -9.0, 4.0)


func _heads() -> void:
	obj("")
	sm.ambience([], 0.2)
	P.set_mode(Player.Mode.LOCKED)
	P.glance(W.house.pos("heads") - Vector3(0, 0.12, 0), 0.45)
	Sfx.play("sting_2", 0.0)
	Sfx.play("sub_drop", -3.0)
	P.trauma = 1.0
	P.lamp(1.1)
	create_tween().tween_property(P.cam, "fov", 50.0, 2.6).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	Hud.pulse(0.45)
	Sfx.muffle(700.0, 1.2)
	var hb := Sfx.loop("heartbeat", self, -3.0, 0.2)
	await wait(2.2)
	await say("s9_14")
	# Сабина входит и видит
	sabina.crumbs = false
	sabina.follow_target = null
	sabina.speed = 1.8
	sabina.go_path([_h(-3.7, -0.4), _h(-4.2, -1.9)])
	await wait(1.7)
	Sfx.muffle(5000.0, 0.6)
	Dialogue.start("s9_15")
	await hush()
	P.glance(sabina.head.global_position, 0.5)
	create_tween().tween_property(P.cam, "fov", 66.0, 0.8)
	sabina.halt("idle_nerv")
	sabina.rig.shiver = 1.5
	sabina.face(P.global_position)
	await talk("s9_", 16, 17)
	sabina.pose = "fixed"
	sabina.play("crouch", 0.8)
	await wait(0.6)
	P.glance(sabina.global_position + Vector3(0, 1.0, 0), 0.6)
	var br := Sfx.loop("breath_panic", sabina.head, -5.0, 0.4, 3.0)
	obj("o_calm")
	await calm_hold(18.0, ["s9_18", "s9_19", "s9_20"], 0.3, [[7.0, 0.15]], false, "h_breathe")
	obj("")
	Sfx.stop(br, 2.0)
	Sfx.stop(hb, 2.0)
	var sob := Sfx.loop("sob", sabina.head, -10.0, 2.0, 3.0)
	await talk("s9_", 21, 22)
	stand(sabina)
	sabina.rig.limp = 0.6
	await talk("s9_", 23, 25)
	Sfx.stop(sob, 4.0)
	create_tween().tween_property(P.cam, "fov", 72.0, 1.0)
	P.lamp()
	sm.ambience([["amb_house", -10.0]])
	P.set_mode(Player.Mode.FREE)


func _weapon() -> void:
	var H := W.house
	await say("s9_26")
	obj("o_weapon")
	var k := _inside(H.pos("knife"), "p_knife", 2.3, 0.75)
	var a := _inside(H.pos("axe"), "p_axe", 2.3, 0.75)
	remind(["s9_82"], [k, a])
	if bot():
		bot().goto([_h(-5.4, -1.0)], a if randf() < 0.5 else k)
	await until(func() -> bool: return k.done or a.done)
	remind([])
	var axe := a.done
	k.enabled = false
	a.enabled = false
	Settings.weapon = "axe" if axe else "knife"
	(H.axe if axe else H.knife).visible = false
	P.take_weapon(Settings.weapon)
	Sfx.play("metal_scrape", -8.0)
	await say("s9_28" if axe else "s9_27")
	sabina.rig.limp = 0.0
	sabina.follow(P)
	sabina.crumbs = true
	Dialogue.queue(["s9_29"])
	Sfx.play_at("crow", _h(-14, -8), -4.0, 14.0)
	obj("o_backdoor")
	await use(_inside(H.pos("back"), "p_open", 2.3, 0.6), [_h(-6.0, -2.6)], ["s9_83"])
	H.back.swing(-100.0, 0.5, "door_slam")
	await wait(0.7)
	Sfx.muffle(20000.0, 0.4)
	finish()
