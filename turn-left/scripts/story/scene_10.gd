extends StoryScene
## Сцена 10. Бегство к машине, дорога домой и то, что дышит сзади.

const HURRY := ["s10_71", "s10_72"]
var truck: Car


func run() -> void:
	if stage < 2:
		await _flee()
		if over:
			return
	await _drive()


func _flee() -> void:
	var L := W.curve.get_baked_length()
	sm.ambience([["amb_deep", -12.0], ["amb_wind", -14.0]])
	W.house.back.swing(-100.0, 0.01, "")
	W.tent_friends.collapse()
	W.fire.level = 0.0
	W.open = ["track", "house"]
	stray = "s10_78"
	P.can_run = true
	P.take_weapon(Settings.weapon)
	P.torch(true, true)
	var sabina: Npc
	if stage == 0:
		P.unmount(v3(Vector2(1.9, -220.4)), 1.5)
		sabina = put("sabina", Vector2(2.6, -219.4), Vector2(0, -215))
		P.glance(v3(Vector2(0.4, -211), 1.2), 0.05)
	else:
		var p := W.curve.sample_baked(118.0)
		P.unmount(v3(p), 0.0)
		P.glance(v3(W.curve.sample_baked(108.0), 1.2), 0.05)
		sabina = put("sabina", W.curve.sample_baked(121.0), p)
	sabina.mood(true)
	sabina.steps_sound = "step_dirt"
	sabina.follow(P, 0.8, 0.8)
	Hud.fade(0.0, 0.7)
	Sfx.music("chase", -12.0, 1.0)
	Sfx.loop("breath_player", P.cam, -14.0, 3.0)
	obj("o_run")
	Hud.hint("h_run", 7.0)
	var to_track := [v3(Vector2(0.6, -211)), v3(Vector2(4.6, -204))]
	if bot():
		bot().run = true
		bot().goto((to_track if stage == 0 else []) + track(L - 4.0 if stage == 0 else 118.0, 100.0))
	if stage == 0:
		Dialogue.queue(["s10_01"])
		remind(HURRY, along(118.0), 9.0)
		await until(func() -> bool: return track_s() < 122.0 and P.global_position.z > -140.0)
		remind([])
		checkpoint = 1
	# навстречу едет пикап
	await _truck(sabina)
	if over:
		return
	if bot():
		bot().run = true
		bot().goto(track(track_s(), 2.0) + [v3(Vector2(6.5, 1.5))])
	Sfx.music("chase", -13.0, 1.0)
	obj("o_run")
	P.can_light = true
	P.torch(true)
	remind(HURRY, along(0.0), 9.0)
	await until(func() -> bool: return track_s() < 12.0)
	remind([])
	Dialogue.queue(["s10_05"])
	var car := W.car
	var dr := car.to_global(Vector3(-0.95, 0.95, -0.1))
	obj("o_car")
	var i := spot(dr, "p_car", 0.0, 2.6)
	i.cone = 0.6
	var side := car.to_global(Vector3(-2.1, 0, 0.2))
	await use(i, [v3(Vector2(7.0, 3.0)), Vector3(side.x, P.global_position.y, side.z)], ["s10_76"])
	Dialogue.queue(["s10_06", "s10_07"])
	Sfx.play("car_door_open", -4.0)
	P.set_mode(Player.Mode.LOCKED)
	P.take_weapon("")
	await Hud.fade(1.0, 0.25).finished
	P.torch(false, true)
	sabina.follow_target = null
	car.seat(sabina, "front", "sit")
	sabina.pose = "sit"
	sabina.idle_clip = "sit"
	var body := npc("saman")
	body.visible = true
	car.seat(body, "driver", "sit")
	body.pose = "fixed"
	body.rig.hide_head = true
	car.hold_wheel(body)
	P.mount_to(car, Car.EYE, 0.0, 2.75, -0.95, 0.7)
	Sfx.play("car_door_close", -3.0)
	await wait(0.4)
	Sfx.play("car_door_close", -5.0)
	Hud.fade(0.0, 0.3)
	# заводим
	obj("o_start")
	Hud.hint("h_key", 8.0)
	remind(["s10_77"], null, 6.0)
	for n in 3:
		var h := 0.0
		press("interact", true)
		var need := 1.5 if n < 2 else 2.0
		Sfx.play("engine_fail" if n < 2 else "engine_start", -3.0)
		while h < need:
			var dt: float = await stepped
			if P.held("interact"):
				h += dt
				_idle = 0.0
			else:
				h = maxf(0.0, h - dt * 2.0)
			Hud.prompt("[E]  " + Loc.t("p_key"), h / need)
			P.shake = 0.25 if P.held("interact") else 0.0
		press("interact", false)
		Hud.prompt("")
		if n == 0:
			Dialogue.queue(["s10_08"])
			Sfx.play_at("roar", v3(Vector2(0, -34), 1.5), 0.0, 14.0)
		await wait(0.5)
		if n < 2:
			await until(func() -> bool: return not P.held("interact"), 1.2)
	remind([])
	P.shake = 0.08
	car.lights(true)
	car.engine(true, "car_drive", -10.0)
	obj("")
	await hush()
	await wait(0.4)
	car.hold_release(body)
	Hud.fade(1.0, 1.0)
	await wait(1.2)
	car.engine(false)


## Пикап возвращается: сойти с колеи, погасить фонарь, пригнуться.
func _truck(sabina: Npc) -> void:
	var s := track_s()
	truck = Car.new()
	truck.kind = "truck"
	truck.world = W
	sm.temp.add_child(truck)
	truck.solid(false)
	var from := maxf(s - 74.0, 4.0)
	truck.position = v3(W.curve.sample_baked(from))
	var nx := W.curve.sample_baked(from + 3.0)
	truck.rotation.y = atan2(-(nx.x - truck.position.x), -(nx.y - truck.position.z))
	truck.lights(true)
	truck.engine(true, "truck_drive", 1.0)
	Sfx.music("tension", -11.0, 1.0)
	Dialogue.start("s10_02")
	obj("o_lights")
	Hud.hint("h_crouch", 6.0)
	var way := track(from, W.curve.get_baked_length(), 5.0)
	var here := W.curve.sample_baked(s)
	var t := (W.curve.sample_baked(s + 1.0) - W.curve.sample_baked(s - 1.0)).normalized()
	var off := here + Vector2(-t.y, t.x) * 5.4
	if bot():
		bot().goto([v3(off)])
	sabina.follow(P, 0.7, 0.6)
	await wait(1.8)
	truck.drive(way, 6.5)
	await wait(0.6)
	Dialogue.start("s10_03")
	sabina.sneak(true)
	if bot():
		P.torch(false)
		press("crouch", true)
	var alarm := 0.0
	var warn := {"s10_73": 0.0, "s10_74": 0.0, "s10_75": 0.0}     # фонарь, колея, стоит в рост
	while true:
		var dt: float = await stepped
		var v := P.global_position - truck.global_position
		if (-truck.global_basis.z).dot(v) < -7.0:
			break
		var pp := Vector2(P.global_position.x, P.global_position.z)
		var lane := pp.distance_to(W.curve.get_closest_point(pp)) < 2.6
		var risk := 0.0
		if v.length() < 40.0:
			if P.light_on:
				risk += 1.5
			if lane:
				risk += 1.8
			if not P.crouched and v.length() < 20.0:
				risk += 0.5
			if P.flat_speed() > 0.4 and v.length() < 16.0:
				risk += 0.6
		if truck.driving_path.is_empty():       # игрок убежал обратно к дому, и пикап приехал туда же
			if v.length() > 16.0:
				truck.lights(false)
				truck.engine(false)
				break
			risk = 9.0
		alarm = clampf(alarm + (risk - 0.3) * dt * 0.55, 0.0, 1.0)
		for id: String in warn:
			var wrong: bool = {"s10_73": P.light_on, "s10_74": lane, "s10_75": not P.crouched and not lane}[id]
			warn[id] = warn[id] + dt if wrong else 0.0
			if warn[id] > 1.0 and not Dialogue.busy():
				warn.erase(id)
				Dialogue.start(id)
				break
		Hud.pulse(alarm * 0.5)
		if alarm >= 1.0:
			truck.path_speed = 0.0
			truck.driving_path.clear()
			truck.brake = true
			Sfx.play_at("skid", truck.global_position, 2.0, 9.0)
			await wait(0.9)
			fail("fail_seen")
			return
	Hud.pulse(0.0)
	await wait(1.6)
	press("crouch", false)
	sabina.sneak(false)
	await say("s10_04")


func _drive() -> void:
	await sm.use_road(false, true)
	Hud.loading(1.0)
	P = sm.player
	sm._reset_player()
	var R := sm.road
	sm.temp = Node3D.new()
	R.add_child(sm.temp)
	var car := Car.new()
	sm.temp.add_child(car)
	car.lights(true)
	car.nav_power(false)
	var sabina := npc("sabina")
	car.seat(sabina, "front", "sit")
	sabina.pose = "sit"
	sabina.idle_clip = "sit"
	sabina.rig.shiver = 0.4
	sabina.look(P.cam)
	var body := npc("saman")
	car.seat(body, "driver", "sit")
	body.pose = "fixed"
	body.set_meta("no_look", true)
	body.rig.hide_head = true
	car.hold_wheel(body)
	P.mount_to(car, Car.EYE, 0.0, 2.75, -0.95, 0.7)
	P.pitch = -0.11
	var D := FinalDrive.new()
	D.road = R
	D.car = car
	D.player = P
	D.gravel = true
	D.sabina = sabina
	D.lane = 0.0
	D.lat = 0.0
	D.lat_max = 1.5
	D.cruise = 9.5
	D.min_speed = 6.0
	D.max_speed = 13.0
	sm.temp.add_child(D)
	D.start(-130.0)
	D.speed = 8.0
	D.load_back_seat([npc("mutant_a"), npc("mutant_c")])
	sm.ambience([["amb_wind", -20.0]])
	checkpoint = 2
	Hud.fade(0.0, 1.8)
	obj("o_away")
	await wait(4.0)
	Hud.hint("h_drive", 6.0)
	_no_brakes(D)
	await say(["s10_09", "s10_10"])
	await wait(3.0)
	await say(["s10_11", "s10_12", "s10_13"])
	# тишина, в которой появляется третье дыхание
	await wait(32.0)
	obj("")
	var back := Node3D.new()
	car.add_child(back)
	back.position = Vector3(-0.2, 0.75, 1.2)
	var br := Sfx.loop("breath_back", back, -1.0, 7.0, 1.6)
	await wait(9.0)
	sabina.look(back)
	await say("s10_14")
	await wait(0.7)
	await say("s10_15")
	car.dome(0.0, 0.05)
	Sfx.volume(br, 6.0, 0.8)
	await wait(1.5)
	await _attack(D, car, sabina, br)


## Тормозит на пустой дороге — Сабина просит ехать.
func _no_brakes(D: FinalDrive) -> void:
	var t := 0.0
	while D.fight == 0.0:
		var dt: float = await stepped
		t = t + dt if P.held("move_back") else 0.0
		if t > 2.0 and not Dialogue.busy():
			Dialogue.queue(["s10_79"])
			return


func _attack(D: FinalDrive, car: Car, sabina: Npc, br: Node) -> void:
	# лампочка в салоне вспыхивает — они всё время были сзади
	Sfx.stop(br, 0.1)
	car.dome(1.1, 0.06)
	D.rise(0, 0.35)
	D.rise(1, 0.3)
	Sfx.play("sting_1", 0.0)
	Sfx.play("roar", -1.0)
	P.trauma = 1.0
	P.glance(car.to_global(Vector3(0.4, 0.95, 0.75)), 0.3)
	obj("o_brake")
	Hud.hint("h_brake", 9.0)
	D.cruise = 13.0
	D.looping = true
	D.fight = 0.7
	Dialogue.start("s10_16")
	press("move_back", true)
	await wait(0.7)
	D.grab()
	await wait(1.6)
	P.glance(car.to_global(Vector3(-0.34, 0.9, -3.0)), 0.5)
	_wobble()
	Dialogue.start("s10_17")
	D.fight = 1.0
	Sfx.play("scream_f", -2.0)
	await wait(2.4)
	Sfx.play("growl", 0.0)
	P.glance(car.to_global(Vector3(0.42, 0.98, 0.35)), 0.3)
	Sfx.play("scream_f", 0.0)
	await wait(0.75)
	# голова
	D.tear_head()
	Dialogue.stop()
	Sfx.play("head_rip", 2.0)
	Sfx.play("bone", 0.0)
	Sfx.play("gore", 0.0)
	Hud.pulse(0.42, Color(0.3, 0.0, 0.0))
	P.trauma = 1.0
	await wait(1.15)
	Dialogue.start("s10_18")
	P.glance(car.to_global(Vector3(0.6, 0.95, -5.0)), 0.35)
	press("move_back", false)
	D.crash()
	await D.crashed
	# удар и обрыв
	Dialogue.stop()
	Sfx.play("crash", 4.0)
	Sfx.play("metal_hit", 2.0)
	Sfx.play("glass", 3.0)
	P.trauma = 1.0
	Hud.fade(1.0, 0.0, Color(0.75, 0.72, 0.68))
	await wait(0.05)
	Hud.fade(1.0, 0.0, Color.BLACK)
	Hud.hide_play()
	await wait(0.42)
	Sfx.silence_all()
	D.quiet(0.01)
	sm.ambience([], 0.01)
	Sfx.music("", 0.01)
	await wait(3.0)
	Sfx.music("credits", -8.0, 2.0)
	var fin := [false]
	Hud.credits(func() -> void: fin[0] = true)
	await until(func() -> bool: return fin[0] or (clock > 5.0 and bot() != null and Engine.time_scale > 1.3 and Dialogue.current == ""), 0.0)
	finish()


func _wobble() -> void:
	for i in 5:
		Sfx.play("skid", -7.0, 0.12)
		await wait(0.8)
