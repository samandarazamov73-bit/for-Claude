extends StoryScene
## Сцена 1. Ночная трасса, навигатор перестраивает маршрут, поворот в лес, знак.


func run() -> void:
	var R := sm.road
	var car := Car.new()
	sm.temp.add_child(car)
	car.lights(true)
	for q: Array in [["sabina", "front", "sit"], ["jasur", "rear_l", "sit_look"], ["anora", "rear_r", "sit2"], ["saman", "driver", "sit"]]:
		var n := npc(q[0])
		n.visible = true
		car.seat(n, q[1], q[2])
		n.idle_clip = q[2]
		n.pose = "sit"
	var body := npc("saman")
	body.pose = "fixed"
	body.set_meta("no_look", true)
	body.rig.hide_head = true
	car.hold_wheel(body)
	P.mount_to(car, Car.EYE, 0.0, 2.75, -0.95, 0.7)
	P.pitch = -0.11
	var D := Driver.new()
	D.road = R
	D.car = car
	D.player = P
	sm.temp.add_child(D)
	D.start(-130.0)
	D.speed = 13.0
	sm.ambience([["amb_wind", -22.0]])
	var radio := Sfx.loop("radio", car.nav, -17.0, 3.0, 3.0, "Music")
	Hud.fade(0.0, 3.0)
	_backseat(D)
	await wait(4.5)
	obj("o_drive")
	Hud.hint("h_drive", 9.0)
	await wait(2.0)
	await talk("s1_", 1, 10)
	Sfx.volume(radio, -10.0, 1.5)
	await wait(1.2)
	await say(["s1_11", "s1_12"])
	Sfx.volume(radio, -24.0, 1.0)
	await wait(6.0)
	Hud.hint("h_skip", 4.0)
	await talk("s1_", 13, 18)
	await wait(8.0)
	await talk("s1_", 19, 25)
	# навигатор
	D.looping = false
	D.cruise = 15.0
	await until(func() -> bool: return car.global_position.z < RoadWorld.TURN_Z + 520.0)
	Sfx.volume(radio, -60.0, 0.3)
	Sfx.play("nav_glitch", -4.0)
	_flicker(car)
	await wait(1.4)
	car.screen("nav_left")
	Sfx.play("nav_beep", -6.0)
	await talk("s1_", 26, 31)
	D.cruise = 13.0
	await until(func() -> bool: return car.global_position.z < RoadWorld.TURN_Z + 215.0)
	Sfx.play("nav_beep", -6.0)
	car.screen("nav_left_near")
	await talk("s1_", 32, 33)
	await until(func() -> bool: return car.global_position.z < RoadWorld.TURN_Z + 82.0)
	D.input_on = false
	D.cruise = 7.0
	await talk("s1_", 34, 35)
	await until(func() -> bool: return car.global_position.z < RoadWorld.TURN_Z + 24.0)
	D.forced_brake = true
	await until(func() -> bool: return D.speed < 0.3)
	Sfx.play("nav_beep", -4.0)
	await talk("s1_", 36, 38)
	# поворотник и поворот
	obj("o_left")
	Hud.hint("h_blinker", 30.0)
	press("blinker_left", true)
	remind(["s1_74", "s1_36"], null, 7.0)
	await until(func() -> bool: return P.held("blinker_left") or P.held("move_left"), 25.0)
	remind([])
	press("blinker_left", false)
	car.blinker = -1
	Hud.hint("h_drive", 6.0)
	await wait(1.0)
	press("move_left", true)
	remind(["s1_75"], null, 5.0)
	await until(func() -> bool: return P.held("move_left") or P.held("move_forward"), 12.0)
	remind([])
	press("move_left", false)
	obj("")
	Hud.hint("")
	D.forced_brake = false
	D.cruise = 5.5
	await until(func() -> bool: return car.global_position.z < RoadWorld.TURN_Z + 9.0)
	D.switch_to(R.branch, 0.0)
	D.lane = 0.0
	Dialogue.queue(["s1_39", "s1_40"])
	await until(func() -> bool: return D.s > 17.0)
	car.blinker = 0
	await _sign(R, D, body)
	Hud.fade(1.0, 1.4)
	D.quiet(1.6)
	await wait(1.8)
	Hud.bars(false, 0.1)
	finish()


## Пассажиры замечают, как водитель ведёт: засмотрелся назад, лезет на обочину, виляет.
func _backseat(D: Driver) -> void:
	var say_ := {"back": "s1_71", "edge": "s1_72", "weave": "s1_73"}
	var t := {"back": 0.0, "edge": 0.0, "weave": 0.0}
	var side := 0.0
	while D.input_on and not say_.is_empty():
		var dt: float = await stepped
		t.back = t.back + dt if absf(wrapf(P.yaw, -PI, PI)) > 1.6 else 0.0
		t.edge = t.edge + dt if absf(D.lat) > D.lat_max - 0.1 else 0.0
		t.weave = maxf(0.0, t.weave - dt * 0.35)
		if absf(D.steer) > 0.7 and signf(D.steer) != side:
			side = signf(D.steer)
			t.weave += 1.0
		for k: String in say_:
			if t[k] > {"back": 4.0, "edge": 1.4, "weave": 5.0}[k]:
				Dialogue.cut_in(say_[k])
				say_.erase(k)
				break


func _flicker(car: Car) -> void:
	for i in 7:
		car.nav_power(i % 2 == 0)
		await wait(randf_range(0.05, 0.16))
	car.nav_power(true)


## Камера выходит через лобовое стекло, поднимается и приближается к знаку, машина проезжает под ней.
func _sign(R: RoadWorld, D: Driver, body: Npc) -> void:
	Hud.bars(true)
	P.set_mode(Player.Mode.LOCKED)
	P.cine = true
	var a := P.rig.global_transform
	var st := R.sign_node.global_transform
	var focus := st * Vector3(0, 1.62, 0)
	var up := (a.origin + focus) / 2.0 + Vector3(0, 2.6, 0)
	var end := st * Vector3(-0.12, 1.75, 1.75)
	var glow := SpotLight3D.new()
	sm.temp.add_child(glow)
	glow.look_at_from_position(st * Vector3(1.4, 3.4, 5.2), focus)
	glow.light_color = Color(0.86, 0.9, 1.0)
	glow.spot_angle = 26.0
	glow.spot_range = 9.0
	glow.light_energy = 0.0
	create_tween().tween_property(glow, "light_energy", 5.0, 4.0)
	var e := 0.0
	var T := 6.4
	Sfx.play("riser", -14.0)
	sm.ambience([["amb_deep", -12.0], ["amb_night", -16.0]])
	while e < T:
		e += await stepped
		var k := smoothstep(0.0, 1.0, clampf(e / T, 0.0, 1.0))
		var p := a.origin.lerp(up, k).lerp(up.lerp(end, k), k)
		var aim := Transform3D(Basis(), p).looking_at(focus.lerp(focus + Vector3(0, 0.0, 0), k), Vector3.UP).basis
		P.rig.global_transform = Transform3D(Basis(a.basis.get_rotation_quaternion().slerp(aim.get_rotation_quaternion(), smoothstep(0.0, 0.55, k))), p)
		P.cam.position = Vector3.ZERO
		P.cam.rotation = Vector3.ZERO
		if e > 1.2:
			body.rig.hide_head = false
		D.cruise = 7.0 if e > 2.0 else 5.0
	Sfx.play("sting_3", -6.0)
	Sfx.play("crow", -10.0)
	e = 0.0
	while e < 3.2:
		var dt: float = await stepped
		e += dt
		P.rig.global_position += -P.rig.global_basis.z * dt * 0.09
