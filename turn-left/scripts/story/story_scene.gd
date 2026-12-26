class_name StoryScene
extends Node
## Основа сцены. Сцена — один последовательный сценарий run(), который ждёт только собственный сигнал stepped.
## Удалили узел — сценарий остановился, поэтому перезапуск и выход в меню безопасны в любой момент.

signal stepped(dt: float)
signal done
signal failed(reason: String)

var sm: StoryManager
var P: Player
var W: ForestWorld
var stage := 0                      ## контрольная точка, с которой начать
var checkpoint := 0                 ## куда вернёт неудача
var clock := 0.0
var over := false

## Что говорят спутники, если игрок ведёт себя не так: каждая реплика звучит один раз.
var stray := ""                     ## ушёл за границу места, где идёт сцена
var dark := ""                      ## идёт в темноте с погашенным фонарём ("-" — только подсказка клавиши)
var glare := {}                     ## светит в лицо: имя -> реплика

## Напоминания: чего от игрока сейчас ждут.
const PATIENCE := 17.0              ## столько секунд можно спокойно стоять
var _ask: Array = []
var _aim: Variant
var _asked := 0
var _idle := 0.0
var _gap := PATIENCE
var _best := INF
var _dark_t := 0.0
var _glare_t := 0.0


func _process(dt: float) -> void:
	if over:
		return                          # сцена кончилась: сценарий замирает там, где стоял
	clock += dt
	stepped.emit(dt)
	if over or not is_instance_valid(P) or P.mode == Player.Mode.LOCKED:
		return
	_patience(dt)
	if P.mode == Player.Mode.FREE:
		_manners(dt)


func run() -> void:
	pass


func finish() -> void:
	if not over:
		over = true
		done.emit()


func fail(reason: String) -> void:
	if not over:
		over = true
		failed.emit(reason)


# --- ожидания ---

func wait(t: float) -> void:
	var e := 0.0
	while e < t:
		e += await stepped


func until(f: Callable, limit := 0.0) -> bool:
	var e := 0.0
	while not f.call():
		e += await stepped
		if limit > 0.0 and e > limit:
			return false
	return true


func hush() -> void:
	while Dialogue.busy():
		await stepped


## Реплики одна за другой: talk("s1_", 1, 12) или say(["s1_01", "s1_05"]).
func say(ids: Variant) -> void:
	Dialogue.queue(ids if ids is Array else [ids])
	await hush()


func talk(prefix: String, a: int, b: int) -> void:
	await say(range_ids(prefix, a, b))


func range_ids(prefix: String, a: int, b: int) -> Array:
	var out := []
	for i in range(a, b + 1):
		out.append("%s%02d" % [prefix, i])
	return out


# --- игрок ---

func obj(key: String) -> void:
	Hud.objective(key)


func bot() -> PlayerBot:
	return P.bot if P.bot and P.bot.active else null


## Ждать, пока игрок подойдёт к точке. path — маршрут для автопрохождения, ask — напоминания, если он медлит.
func reach(p: Vector3, r: float, path := [], ask := []) -> void:
	if bot():
		bot().goto(path + [p])
	remind(ask, p)
	await until(func() -> bool: return Vector2(P.global_position.x - p.x, P.global_position.z - p.z).length() < r)
	remind([])
	if bot():
		bot().goto([])


func use(i: Interactable, path := [], ask := []) -> void:
	if bot():
		bot().goto(path, i)
	remind(ask, i)
	await until(func() -> bool: return not is_instance_valid(i) or i.done)
	remind([])
	if bot():
		bot().look = null


func press(action: String, on: bool) -> void:
	if bot():
		bot().hold[action] = on


func spot(pos: Vector3, key: String, hold := 0.0, r := 2.3) -> Interactable:
	return Interactable.make(sm.temp, pos, key, hold, r)


# --- если игрок медлит или делает не то ---

## С этой минуты игрока ждут. Стоит на месте или уходит от цели — спутник говорит очередную реплику из ask,
## после второй над целью появляется метка. Каждая реплика звучит не больше двух раз.
## aim — куда нужно прийти: точка, узел, список точек действия или Callable -> [точка, сколько метров осталось].
func remind(ask: Array, aim: Variant = null, patience := PATIENCE) -> void:
	_ask = ask
	_aim = aim
	_asked = 0
	_idle = 0.0
	_gap = patience
	_best = INF
	Hud.marker(null)
	if bot() and not ask.is_empty():
		bot().idle = sm.lag


func _patience(dt: float) -> void:
	if _ask.is_empty():
		return
	var a := _where()
	if _asked > 1:
		Hud.marker(a[0])
	if a[1] < _best - 0.8 or P.holding() > 0.0:
		_best = minf(_best, a[1])
		_idle = 0.0
	if Dialogue.busy():
		return
	_idle += dt * (2.2 if a[1] > _best + 6.0 else 1.0)
	if _idle > _gap:
		_idle = 0.0
		_gap = minf(_gap * 1.3, 40.0)
		if _asked < _ask.size() * 2:
			Dialogue.queue([_ask[_asked % _ask.size()]])
		_asked += 1


## [точка цели или null, сколько до неё осталось]
func _where() -> Array:
	if _aim is Callable:
		return (_aim as Callable).call()
	var best := [null, 0.0]
	for q: Variant in (_aim if _aim is Array else [_aim]):
		if q == null or (q is Object and not is_instance_valid(q)) or (q is Interactable and not (q as Interactable).enabled):
			continue
		var p: Vector3 = (q as Node3D).global_position if q is Node3D else q + Vector3(0, 0.9, 0)
		var d := Vector2(p.x - P.global_position.x, p.z - P.global_position.z).length()
		if best[0] == null or d < best[1]:
			best = [p, d]
	return best


## Цель в конце колеи: метка бежит впереди игрока.
func along(to: float) -> Callable:
	return func() -> Array:
		var s := track_s()
		return [v3(W.curve.sample_baked(move_toward(s, to, 16.0)), 1.0), absf(to - s)]


func _strayed() -> void:
	if stray != "" and not Dialogue.busy():
		Dialogue.queue([stray])
		stray = ""


## Фонарь: в темноте нужен, а в лицо светить не надо.
func _manners(dt: float) -> void:
	_dark_t = _dark_t + dt if dark != "" and P.can_light and not P.light_on else 0.0
	if _dark_t > 9.0 and not Dialogue.busy():
		_dark_t = -30.0
		Hud.hint("h_light", 5.0)
		if dark != "-":
			Dialogue.queue([dark])
			dark = "-"
	var hit := ""
	if P.light_on:
		for n: String in glare:
			var v := npc(n).head.global_position - P.eye()
			if npc(n).visible and v.length() < 3.5 and -P.rig.global_basis.z.dot(v.normalized()) > 0.985:
				hit = n
	_glare_t = _glare_t + dt if hit != "" else 0.0
	if _glare_t > 2.2 and not Dialogue.busy():
		Dialogue.queue([glare[hit]])
		glare.erase(hit)


# --- актёры ---

func npc(n: String) -> Npc:
	return sm.npc(n)


## Поставить персонажа: место, куда смотрит, анимация.
func put(n: String, at: Vector2, to: Vector2, clip := "") -> Npc:
	var x := npc(n)
	x.visible = true
	x.process_mode = Node.PROCESS_MODE_INHERIT
	x.pose = "stand"
	x.ground_lock = true
	x.world = sm.world
	x.rig.asleep = false
	x.rig.limp = 0.0
	x.rig.leg_up = 0.0
	x.halt(clip)
	x.place(Vector3(at.x, sm.world.height(at.x, at.y), at.y), atan2(to.x - at.x, to.y - at.y))
	x.look(P.cam)
	if x not in P.npcs:
		P.npcs.append(x)
	return x


func sit(n: String, at: Vector2, yaw: float, dy := 0.0, clip := "sit") -> Npc:
	var x := put(n, at, at + Vector2(sin(yaw), cos(yaw)))
	x.pose = "sit"
	x.idle_clip = clip
	x.ground_lock = false
	x.position.y = sm.world.height(at.x, at.y) + dy
	x.play(clip, 0.0)
	x.offset_anim(randf() * 4.0)
	return x


func stand(x: Npc) -> void:
	x.pose = "stand"
	x.idle_clip = "idle_nerv" if x.scared else "idle1"
	x.ground_lock = true
	x.play(x.idle_clip, 0.5)


func hide(n: String) -> void:
	var x := npc(n)
	x.halt()
	x.visible = false
	P.npcs.erase(x)


func mutant(n: String, at: Vector2, to: Vector2) -> Mutant:
	var m := put(n, at, to) as Mutant
	m.player = P
	m.voice = true
	m.hunting = false
	m.alarm = 0.0
	P.npcs.erase(m)
	m.rig.target = null
	m.play(m.idle_clip)
	return m


func v3(p: Vector2, up := 0.0) -> Vector3:
	return Vector3(p.x, sm.world.height(p.x, p.y) + up, p.y)


# --- лес ---

## Точки колеи лагерь -> дом между путями s0 и s1.
func track(s0: float, s1: float, step := 6.0) -> Array:
	var out := []
	var n := maxi(1, int(absf(s1 - s0) / step))
	for i in range(1, n + 1):
		out.append(v3(W.curve.sample_baked(lerpf(s0, s1, float(i) / n))))
	return out


func track_s() -> float:
	return W.curve.get_closest_offset(Vector2(P.global_position.x, P.global_position.z))


func trail(i: int, back := false) -> Array:
	var out := []
	for q: Vector2 in ForestWorld.TRAILS[i]:
		out.append(v3(q))
	if back:
		out.reverse()
	return out


## Невидимые шаги: идут от a к b.
func ghost_steps(a: Vector2, b: Vector2, n: int, gap := 0.62, db := 0.0, snd := "step_heavy") -> void:
	for i in n:
		var p := v3(a.lerp(b, float(i) / maxf(n - 1, 1)), 0.1)
		Sfx.play_at(snd, p, db, 7.0, 0.1)
		if randf() < 0.3:
			Sfx.play_at("twig", p, db - 3.0, 7.0, 0.12)
		await wait(gap * randf_range(0.85, 1.2))


# --- успокоить ---

## Удерживание «тихо»: спокойствие растёт, пока держишь пробел, и падает, если отпустить.
## shocks — моменты испуга [секунда, насколько], plea — что скажет Сабина, если не помогать.
## Возвращает false, если спокойствие кончилось.
func calm_hold(time: float, lines: Array, start := 0.55, shocks := [], can_fail := true, key := "h_calm", plea := "") -> bool:
	Hud.hint(key, 8.0)
	var idle := 0.0
	var ready := false                  # пока не нашёл клавишу, спокойствие тает медленно
	var level := start
	var e := 0.0
	var li := 0
	var beat := 0.0
	var gap := 0.0
	var k := 0
	press("calm", true)
	while e < time or level < 0.3:
		var dt: float = await stepped
		e += dt
		var on := P.held("calm")
		ready = ready or on or e > 7.0
		level += (0.105 if on else -0.15 if ready else -0.045) * dt
		idle = 0.0 if on else idle + dt
		if idle > 2.0 and plea != "" and not Dialogue.busy():
			Dialogue.start(plea)
			plea = ""
		if idle > 3.0:                    # не держит — напомнить клавишу
			Hud.hint(key, 5.0)
			idle = -4.0
		if k < shocks.size() and e > shocks[k][0]:
			level -= shocks[k][1]
			P.trauma = maxf(P.trauma, 0.35)
			k += 1
		level = clampf(level, 0.0 if can_fail else 0.06, 1.0)
		Hud.calm(level, true)
		Hud.pulse((1.0 - level) * 0.35)
		gap -= dt
		if on and not Dialogue.busy() and gap <= 0.0 and li < lines.size():
			Dialogue.start(lines[li])
			li += 1
			gap = 1.6
		beat -= dt
		if beat <= 0.0:
			beat = lerpf(0.55, 1.15, level)
			Sfx.play("heartbeat", lerpf(-4.0, -16.0, level))
			Hud.calm_beat()
		if level <= 0.0 and can_fail:
			press("calm", false)
			Hud.calm(0.0, false)
			return false
	press("calm", false)
	Hud.calm(1.0, false)
	Hud.hint("")
	Hud.pulse(0.0)
	return true
