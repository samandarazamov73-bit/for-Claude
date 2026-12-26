extends StoryScene
## Сцена 8. Дом. Чужаки выходят — спрятаться и не двигаться, пока они не уедут.

## Укрытия: деревья слева и справа от дома и угол с ящиками.
const ZONES := [Vector2(-4.4, -192.6), Vector2(21.6, -193.9), Vector2(20.4, -214.6)]

var van: Car
var truck: Car
var ms: Array = []
var hidden := false
var caught := false
var _found := false


func run() -> void:
	sm.ambience([["amb_deep", -13.0], ["amb_wind", -17.0]])
	van = _car("van", Vector2(1.6, -204.4), 100.0)
	truck = _car("truck", Vector2(18.2, -205.4), 78.0)
	var sabina := put("sabina", Vector2(4.6, -181.4), Vector2(8, -200))
	sabina.mood(true)
	sabina.walk_clip = "walk_slow"
	P.can_run = true
	P.can_light = false
	W.open = ["track", "house"]
	W.track_from = 168.0
	stray = "s8_77"
	if stage == 0:
		P.unmount(v3(Vector2(3.4, -182.0)), 0.0)
		P.glance(v3(Vector2(7, -211), 2.0), 0.05)
		Hud.fade(0.0, 1.5)
		await wait(2.0)
		await talk("s8_", 1, 3)
		sabina.follow(P, 0.8, 0.9)
		obj("o_house")
		var near := v3(Vector2(6.0, -192.0))
		if bot():
			bot().goto([near])
		remind(["s8_71", "s8_72"], near)
		await until(func() -> bool: return P.global_position.z < -188.5)
		remind([])
		if bot():
			bot().goto([])
	else:
		P.unmount(v3(Vector2(5.4, -188.6)), 0.0)
		P.glance(v3(Vector2(7, -211), 2.0), 0.05)
		sabina.place(v3(Vector2(4.4, -187.8)))
		Hud.fade(0.0, 0.6)
		await wait(0.7)
	checkpoint = 1
	await _hide(sabina)


func _car(kind: String, at: Vector2, deg: float) -> Car:
	var c := Car.new()
	c.kind = kind
	c.world = W
	sm.temp.add_child(c)
	c.position = v3(at)
	c.rotation.y = deg_to_rad(deg)
	return c


func _hide(sabina: Npc) -> void:
	var door := W.house.pos("front")
	W.house.front.swing(-105.0, 1.1)
	Sfx.play_at("door_open", door, 2.0, 9.0)
	Sfx.play("sting_3", -8.0)
	Dialogue.start("s8_04")
	obj("o_hide")
	Hud.hint("h_run", 5.0)
	Sfx.music("tension", -12.0, 2.0)
	P.trauma = 0.3
	sabina.halt()
	sabina.sneak(true)
	sabina.speed = 3.0
	var zone := 0 if P.global_position.x < 11.0 else 1
	sabina.go(v3(ZONES[zone] + Vector2(-0.75, -0.5) if zone == 0 else ZONES[zone] + Vector2(0.8, 0.5)), 0.25)
	if bot():
		bot().run = true
		bot().goto([v3(ZONES[zone])])
	for i in 3:
		var m := mutant(["mutant_a", "mutant_b", "mutant_c"][i], Vector2(6.0, -210.9), Vector2(6, -200))
		m.visible = false
		m.spotted.connect(func() -> void: caught = true)
		ms.append(m)
	await _pass(1.6)
	_out(0, [Vector2(6.2, -207.0), Vector2(5.0, -203.0)])
	await _pass(1.8)
	_out(1, [Vector2(6.0, -207.6), Vector2(11.5, -203.8), Vector2(13.8, -206.6)])
	await _pass(1.8)
	_out(2, [Vector2(6.8, -207.8), Vector2(8.0, -204.6)])
	if not hidden:
		Dialogue.start("s8_73")
	await _pass(5.0)
	Sfx.play_at("door_slam", door, 0.0, 9.0)
	W.house.front.swing(0.0, 0.4, "")
	Dialogue.queue(["s8_05"])
	van.lights(true)
	Sfx.play_at("ui_click", van.global_position, 2.0, 5.0)
	for m: Mutant in ms:
		m.hunting = true
	obj("o_still")
	Hud.hint("h_still", 7.0)
	if bot():
		bot().run = false
		bot().look = v3(Vector2(7, -205), 1.2)
		press("crouch", true)
	await _pass(6.0)
	# один идёт прямо к укрытию и принюхивается
	var near: Vector2 = ZONES[_nearest()]
	var stop := near + (Vector2(8, -204) - near).normalized() * 4.6
	ms[0].patrol_points = []
	ms[0].give_torch(true)
	ms[0].torch.light_energy = 15.0
	ms[0].torch_sweep = 3.2
	Sfx.play_at("flashlight", ms[0].head.global_position, 0.0, 6.0)
	ms[0].go(v3(stop), 0.3)
	await _pass(11.0)
	Sfx.play_at("growl", ms[0].head.global_position, 1.0, 6.0)
	ms[0].face(v3(near))
	await _pass(5.5)
	Sfx.play_at("reverse_breath", ms[0].head.global_position, 2.0, 5.0)
	await _pass(3.0)
	Sfx.play_at("mutant_laugh", ms[1].head.global_position, 1.0, 9.0)
	await _pass(1.6)
	# рассаживаются и уезжают
	for m: Mutant in ms:
		m.hunting = false
	ms[1].board(truck, truck.to_global(Vector3(-1.5, 0, -0.2)))
	ms[2].board(van, van.to_global(Vector3(1.5, 0, -0.4)))
	ms[0].speed = 1.5
	ms[0].board(van, van.to_global(Vector3(-1.5, 0, -0.4)), "door_fl")
	await _pass(6.0)
	await _start(truck)
	await until(func() -> bool: return not ms[0].visible, 14.0)
	await _start(van)
	truck.drive(_road(), 6.0)
	await _pass(2.6)
	van.drive(_road(), 6.0)
	Sfx.volume(van.get_meta("snd"), 2.0, 1.0)
	await _pass(9.5)
	Sfx.music("", 4.0)
	await talk("s8_", 6, 8)
	press("crouch", false)
	await wait(1.5)
	# к двери
	sabina.sneak(false)
	sabina.speed = 1.3
	sabina.follow(P, 0.7, 0.9)
	obj("o_enter")
	P.can_light = true
	P.can_run = false
	var d := spot(door + Vector3(0, 0, 0.1), "p_open", 0.0, 2.4)
	_impatient(sabina, d)
	await use(d, [v3(Vector2(5.0, -200.0)), v3(Vector2(6.0, -209.6))], ["s8_74", "s8_75", "s8_76"])
	W.house.front.swing(-105.0, 1.8)
	await wait(0.9)
	finish()


## Игрок так и не заходит: после третьей просьбы Сабина идёт к двери сама.
func _impatient(sabina: Npc, d: Interactable) -> void:
	await until(func() -> bool: return d.done or (_asked == 3 and not Dialogue.busy()))
	if d.done:
		return
	sabina.follow_target = null
	sabina.go_path([v3(Vector2(5.4, -204.0)), d.global_position + Vector3(0, 0, 1.0)])
	await until(func() -> bool: return d.done or not sabina.moving)
	if not d.done:
		sabina.face(d.global_position)
		await wait(0.8)
		d.use()


func _out(i: int, pts: Array) -> void:
	var m: Mutant = ms[i]
	m.visible = true
	m.patrol(pts.map(func(q: Vector2) -> Vector3: return v3(q)))


func _nearest() -> int:
	var p := Vector2(P.global_position.x, P.global_position.z)
	var b := 0
	for i in ZONES.size():
		if p.distance_to(ZONES[i]) < p.distance_to(ZONES[b]):
			b = i
	return b


## Ждать и всё это время следить, спрятан ли игрок. Заметили — сценарий дальше не идёт.
func _pass(t: float) -> void:
	var e := 0.0
	while e < t or caught:
		var dt: float = await stepped
		e += dt
		hidden = Vector2(P.global_position.x, P.global_position.z).distance_to(ZONES[_nearest()]) < 2.4
		var a := 0.0
		for m: Mutant in ms:
			m.player_hidden = hidden
			a = maxf(a, m.alarm)
		Hud.pulse(a * 0.5)
		if a > 0.35 and fmod(clock, 0.7) < dt:
			Sfx.play("heartbeat", lerpf(-12.0, -2.0, a))
		for c: Car in [van, truck]:       # выскочил под фары
			if c.speed > 1.0 and not hidden and c.global_position.distance_to(P.global_position) < 14.0 and (-c.global_basis.z).dot(P.global_position - c.global_position) > 0.0:
				caught = true
		if caught and not _found:
			_found = true
			_caught()


func _caught() -> void:
	Dialogue.start("s8_09")
	for m: Mutant in ms:
		m.hold()
		m.speed = 3.4
		m.go(P.global_position, 1.0)
	for c: Car in [van, truck]:
		c.driving_path.clear()
		c.speed = 0.0
	Sfx.play_at("roar", ms[0].head.global_position, 4.0, 12.0)
	P.set_mode(Player.Mode.LOCKED)
	P.glance((van if van.global_position.distance_to(P.global_position) < 14.0 and not ms[0].visible else ms[0].head).global_position, 0.3)
	await wait(1.6)
	fail("fail_seen")


func _start(c: Car) -> void:
	Sfx.play_at("truck_start", c.global_position, 3.0, 10.0)
	await _pass(1.3)
	c.lights(true)
	c.engine(true, "truck_drive", -2.0)
	c.set_meta("snd", c._engine)


func _road() -> Array:
	var out := []
	for q: Vector2 in ForestWorld.YARD.slice(1):
		out.append(v3(q))
	return out
