extends CanvasLayer
## Весь экранный интерфейс: субтитры, цель, подсказки, шкала спокойствия, затемнения, титры сцен, меню.
## Оформление — дорожный знак и навигатор: янтарный, молочный, почти чёрный; шрифт Overpass (наследник Highway Gothic).

const AMBER := Color("e2a21c")
const CREAM := Color("e9e4d4")
const DARK := Color("0b0e13")

var font: Font = load("res://fonts/ui_regular.tres")
var bold: Font = load("res://fonts/ui_bold.tres")
var heavy: Font = load("res://fonts/ui_heavy.tres")
var theme := Theme.new()
var menu: GameMenu

var _root: Control
var _fx: ShaderMaterial
var _sub: PanelContainer
var _sub_text: RichTextLabel
var _obj: HBoxContainer
var _obj_text: Label
var _obj_key := ""
var _obj_note := ""
var _prompt: VBoxContainer
var _prompt_text: Label
var _ring: Ring
var _dot: ColorRect
var _hint: Label
var _hint_t := 0.0
var _calm: CalmBar
var _fade: ColorRect
var _bars: Array[ColorRect] = []
var _title: VBoxContainer
var _title_tw: Tween
var _center_tw: Tween
var _fade_tw: Tween
var _marker: Marker
var _loading: Control
var _ready_once := false      ## первая загрузка в этом запуске уже прошла
var _credits: Control
var _center: Label


class Ring extends Control:
	var value := 0.0:
		set(v):
			value = v
			queue_redraw()

	func _draw() -> void:
		var c := size / 2.0
		draw_arc(c, 17.0, 0.0, TAU, 40, Color(0.91, 0.89, 0.83, 0.28), 2.5, true)
		if value > 0.0:
			draw_arc(c, 17.0, -PI / 2.0, -PI / 2.0 + TAU * minf(value, 1.0), 40, Color("e2a21c"), 4.0, true)


## Стрелка «налево» с дорожного знака — маркер цели и пункта меню.
class TurnArrow extends Control:
	var color := Color("e2a21c")

	func _draw() -> void:
		var k := size.y / 24.0
		var pts := PackedVector2Array([Vector2(20, 23), Vector2(20, 11.5), Vector2(17.5, 9), Vector2(9.5, 9), Vector2(9.5, 13.5), Vector2(1.5, 6.8), Vector2(9.5, 0.5), Vector2(9.5, 4.8), Vector2(18.5, 4.8), Vector2(24, 10.3), Vector2(24, 23)])
		for i in pts.size():
			pts[i] *= k
		draw_colored_polygon(pts, color)


## Метка цели для того, кто заблудился: ромб над нужным местом, за краем экрана — стрелка к нему.
class Marker extends Control:
	var goal: Variant                ## Vector3 или null
	var _a := 0.0

	func _process(dt: float) -> void:
		_a = move_toward(_a, 1.0 if goal != null else 0.0, dt * 1.5)
		visible = _a > 0.0
		if visible and goal != null:
			queue_redraw()

	func _draw() -> void:
		var cam := get_viewport().get_camera_3d()
		if goal == null or cam == null:
			return
		var c := size / 2.0
		var l: Vector3 = cam.global_transform.affine_inverse() * (goal as Vector3)
		var p := cam.unproject_position(goal) if l.z < 0.0 else Vector2.INF
		var m := 70.0
		var col := Color(Hud.AMBER, _a * (0.62 + 0.25 * sin(Time.get_ticks_msec() * 0.004)))
		if Rect2(Vector2(m, m), size - Vector2(m, m) * 2.0).has_point(p):
			for q: Array in [[9.0, Color(Hud.DARK, _a * 0.6)], [6.5, col]]:
				var r: float = q[0]
				draw_colored_polygon(PackedVector2Array([p + Vector2(0, -r), p + Vector2(r, 0), p + Vector2(0, r), p + Vector2(-r, 0)]), q[1])
			return
		# за кадром: стрелка у края в ту сторону, куда повернуться
		var d := Vector2(1.0 if l.x > 0.0 else -1.0, 0.0)
		if l.z < 0.0 and p.x > m and p.x < size.x - m:
			d = Vector2(0.0, signf(p.y - c.y))
		var e := Vector2(clampf(p.x, m, size.x - m) if d.x == 0.0 else c.x, c.y) + d * (c - Vector2(m, m))
		var s := Vector2(-d.y, d.x) * 9.0
		draw_colored_polygon(PackedVector2Array([e + d * 20.0, e + s, e + d * 5.0, e - s]), col)


class CalmBar extends Control:
	var value := 0.0
	var beat := 0.0

	func _process(dt: float) -> void:
		if visible:
			beat = maxf(0.0, beat - dt * 3.0)
			queue_redraw()

	func _draw() -> void:
		var w := size.x
		var y := size.y / 2.0
		draw_line(Vector2(0, y), Vector2(w, y), Color(0.91, 0.89, 0.83, 0.2), 6.0, true)
		var c := Color("e9e4d4").lerp(Color("b3261e"), clampf(value * 1.3, 0.0, 1.0))
		draw_line(Vector2(w * 0.5 * (1.0 - value), y), Vector2(w * 0.5 * (1.0 + value), y), c, 6.0 + beat * 6.0, true)


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme.default_font = font
	theme.default_font_size = 22
	_root = Control.new()
	_root.theme = theme
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	var fx := ColorRect.new()
	_fx = ShaderMaterial.new()
	_fx.shader = load("res://shaders/screen.gdshader")
	fx.material = _fx
	_full(fx)
	for i in 2:
		var b := ColorRect.new()
		b.color = Color.BLACK
		b.set_anchors_preset(Control.PRESET_TOP_WIDE if i == 0 else Control.PRESET_BOTTOM_WIDE)
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_root.add_child(b)
		_bars.append(b)
	_build_play()
	_fade = ColorRect.new()
	_fade.color = Color.BLACK
	_full(_fade)
	_build_title()
	_build_loading()
	menu = GameMenu.new()
	menu.visible = false
	_full(menu)
	Loc.language_changed.connect(func() -> void: objective(_obj_key, _obj_note, true))
	hide_play()


func _full(c: Control) -> void:
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(c)


func _label(size_px: int, f: Font, color := CREAM, shadow := true) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", f)
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", color)
	if shadow:
		l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.75))
		l.add_theme_constant_override("shadow_offset_y", 1)
		l.add_theme_constant_override("shadow_outline_size", 5)
	return l


func _build_play() -> void:
	# субтитры
	_sub = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.02, 0.025, 0.035, 0.62)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	sb.content_margin_top = 9
	sb.content_margin_bottom = 9
	_sub.add_theme_stylebox_override("panel", sb)
	_sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sub_text = RichTextLabel.new()
	_sub_text.bbcode_enabled = true
	_sub_text.fit_content = true
	_sub_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sub_text.scroll_active = false
	_sub_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sub_text.add_theme_font_override("normal_font", font)
	_sub_text.add_theme_font_override("bold_font", bold)
	_sub.add_child(_sub_text)
	_root.add_child(_sub)
	_marker = Marker.new()
	_marker.set_anchors_preset(Control.PRESET_FULL_RECT)
	_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_marker)
	# цель
	_obj = HBoxContainer.new()
	_obj.position = Vector2(44, 40)
	_obj.add_theme_constant_override("separation", 14)
	var ar := TurnArrow.new()
	ar.custom_minimum_size = Vector2(26, 26)
	_obj.add_child(ar)
	_obj_text = _label(23, bold)
	_obj.add_child(_obj_text)
	_obj.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_obj)
	# прицел-точка и действие
	_dot = ColorRect.new()
	_dot.color = Color(0.91, 0.89, 0.83, 0.45)
	_dot.set_anchors_preset(Control.PRESET_CENTER)
	_dot.offset_left = -1.5
	_dot.offset_right = 1.5
	_dot.offset_top = -1.5
	_dot.offset_bottom = 1.5
	_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_dot)
	_prompt = VBoxContainer.new()
	_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ring = Ring.new()
	_ring.custom_minimum_size = Vector2(40, 40)
	_ring.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_prompt.add_child(_ring)
	_prompt_text = _label(21, bold)
	_prompt_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.add_child(_prompt_text)
	_root.add_child(_prompt)
	# подсказка клавиш
	_hint = _label(20, font, Color(0.91, 0.89, 0.83, 0.85))
	_hint.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint.offset_left = 44
	_hint.offset_bottom = -34
	_root.add_child(_hint)
	# спокойствие
	_calm = CalmBar.new()
	_calm.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_calm.offset_left = -170
	_calm.offset_right = 170
	_calm.offset_top = -196
	_calm.offset_bottom = -176
	_calm.visible = false
	_calm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_calm)


func _build_title() -> void:
	_title = VBoxContainer.new()
	_title.alignment = BoxContainer.ALIGNMENT_CENTER
	_title.modulate.a = 0.0
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title.add_theme_constant_override("separation", 2)
	var a := _label(24, font, AMBER)
	a.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var b := _label(54, heavy)
	b.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_child(a)
	_title.add_child(b)
	_root.add_child(_title)
	_center = _label(34, bold)
	_center.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_center.modulate.a = 0.0
	_root.add_child(_center)


func _build_loading() -> void:
	_loading = Control.new()
	_full(_loading)
	var bar := ColorRect.new()
	bar.name = "bar"
	bar.color = AMBER
	bar.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	bar.offset_top = -5
	_loading.add_child(bar)
	var l := _label(22, font)
	l.name = "text"
	l.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	l.grow_vertical = Control.GROW_DIRECTION_BEGIN
	l.offset_left = 44
	l.offset_bottom = -34
	_loading.add_child(l)
	_loading.visible = false


# --- для игры ---

func hide_play() -> void:
	subtitle("", "")
	objective("")
	prompt("")
	_hint_t = 0.0
	_hint.modulate.a = 0.0
	_calm.visible = false
	_dot.visible = false
	marker(null)
	pulse(0.0)
	eyelids(0.0)
	for tw: Tween in [_title_tw, _center_tw]:
		if tw:
			tw.kill()
	_title.modulate.a = 0.0
	_center.modulate.a = 0.0
	if is_instance_valid(_credits):
		_credits.queue_free()


## Все надписи разом под чёрным экраном: видеокарта учится их рисовать, и первая реплика не дёргает кадр.
func rehearse() -> void:
	subtitle("0", "0")
	objective("o_drive", "0", true)
	_obj.modulate.a = 1.0
	prompt("0", 0.5)
	calm(0.5)
	_dot.visible = true
	_hint.text = "0"
	_hint.modulate.a = 1.0


func crosshair(on: bool) -> void:
	_dot.visible = on


func subtitle(who: String, text: String, color := CREAM) -> void:
	_sub.visible = text != ""
	if text == "":
		return
	var s := int(26 * Settings.subtitle_scale)
	_sub_text.add_theme_font_size_override("normal_font_size", s)
	_sub_text.add_theme_font_size_override("bold_font_size", s)
	var raw := who + ":  " + text
	var w := font.get_string_size(raw, HORIZONTAL_ALIGNMENT_LEFT, -1, s).x + 12.0
	_sub_text.custom_minimum_size.x = minf(w, minf(1000.0, _root.size.x * 0.72))
	_sub_text.text = "[center][b][color=#%s]%s[/color][/b]  %s[/center]" % [color.to_html(false), who, text]


## note — короткая приписка к цели, например «1 / 3».
func objective(key: String, note := "", silent := false) -> void:
	var fresh := key != "" and key != _obj_key and not silent
	_obj_key = key
	_obj_note = note
	_obj.visible = key != ""
	_obj_text.text = (Loc.t(key) + "   " + note).strip_edges() if key != "" else ""
	if fresh:
		Sfx.ui("ui_ok", -14.0)
		_obj.modulate.a = 0.0
		_obj.position.x = 20.0
		var tw := create_tween().set_parallel()
		tw.tween_property(_obj, "modulate:a", 1.0, 0.5)
		tw.tween_property(_obj, "position:x", 44.0, 0.6).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)


func prompt(text: String, progress := 0.0) -> void:
	_prompt.visible = text != ""
	if text != "" and _prompt_text.text != text:
		_prompt_text.text = text
	_ring.value = progress


## Показать, где цель (Vector3), или убрать метку (null).
func marker(goal: Variant) -> void:
	_marker.goal = goal


func hint(key: String, time := 6.0) -> void:
	_hint.text = Loc.t(key) if key != "" else ""
	_hint_t = time if key != "" else 0.0


func calm(value: float, on := true) -> void:
	_calm.visible = on
	_calm.value = value


func calm_beat() -> void:
	_calm.beat = 1.0


func pulse(a: float, color := Color(0.25, 0.0, 0.0)) -> void:
	_fx.set_shader_parameter("pulse", Color(color.r, color.g, color.b, a))


func eyelids(v: float) -> void:
	_fx.set_shader_parameter("eyelids", v)


func bars(on: bool, time := 0.8) -> void:
	var h := _root.size.y * 0.105 if on else 0.0
	var tw := create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_bars[0], "offset_bottom", h, time)
	tw.tween_property(_bars[1], "offset_top", -h, time)


func fade(to: float, time := 1.0, color := Color.BLACK) -> Tween:
	if _fade_tw and _fade_tw.is_valid():
		_fade_tw.kill()
	var from := _fade.color.a
	_fade.color = Color(color.r, color.g, color.b, from)
	if time <= 0.0:
		_fade.color.a = to
	_fade_tw = create_tween()
	_fade_tw.tween_property(_fade, "color:a", to, maxf(time, 0.001))
	return _fade_tw


func chapter(i: int) -> void:
	(_title.get_child(0) as Label).text = str(i)
	(_title.get_child(1) as Label).text = Loc.t("sc%d" % i)
	if _title_tw:
		_title_tw.kill()
	_title_tw = create_tween()
	_title_tw.tween_property(_title, "modulate:a", 1.0, 0.9)
	_title_tw.tween_interval(2.2)
	_title_tw.tween_property(_title, "modulate:a", 0.0, 0.9)


func center_text(key: String, time := 3.0) -> void:
	_center.text = Loc.t(key)
	if _center_tw:
		_center_tw.kill()
	_center_tw = create_tween()
	_center_tw.tween_property(_center, "modulate:a", 1.0, 0.6)
	_center_tw.tween_interval(time)
	_center_tw.tween_property(_center, "modulate:a", 0.0, 0.8)


func loading(v: float) -> void:
	_loading.visible = v < 1.0
	(_loading.get_node("text") as Label).text = Loc.t("loading_first" if Settings.first_run and not _ready_once else "loading")
	_ready_once = _ready_once or v >= 1.0
	var b: ColorRect = _loading.get_node("bar")
	b.offset_right = _root.size.x * v


## Плашки, чей размер зависит от текста, каждый кадр ставятся от края экрана: так они не «уползают».
func _layout() -> void:
	var s := _root.size
	for e: Array in [[_sub, 1.0, -64.0], [_prompt, 0.5, 26.0], [_title, 0.5, 0.0], [_center, 0.5, 0.0]]:
		var c: Control = e[0]
		if not c.visible:
			continue
		var m := c.get_combined_minimum_size()
		c.size = m
		var y: float = s.y * e[1] + e[2]
		if c == _sub:
			y -= m.y
		elif c != _prompt:
			y -= m.y / 2.0
		c.position = Vector2((s.x - m.x) / 2.0, y)


func _process(dt: float) -> void:
	_layout()
	_hint_t = maxf(0.0, _hint_t - dt)
	_hint.modulate.a = move_toward(_hint.modulate.a, 1.0 if _hint_t > 0.0 else 0.0, dt * 2.5)


# --- титры ---

func credits(done: Callable) -> void:
	_credits = Control.new()
	_full(_credits)
	_root.move_child(_credits, menu.get_index())
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_TOP_WIDE)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 6)
	_credits.add_child(box)
	var add := func(text: String, px: int, f: Font, c: Color, gap := 0) -> void:
		if gap > 0:
			var s := Control.new()
			s.custom_minimum_size.y = gap
			box.add_child(s)
		var l := _label(px, f, c, false)
		l.text = text
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(l)
	add.call(Loc.t("title"), 64, heavy, CREAM)
	add.call(Loc.t("cr_cast"), 22, font, AMBER, 90)
	for n in ["saman", "sabina", "jasur", "anora"]:
		add.call(Loc.speaker(n), 34, bold, CREAM)
	add.call(Loc.t("cr_assets"), 22, font, AMBER, 80)
	for l in ["Poly Haven — CC0", "Microsoft Rocketbox — MIT", "Freesound / FSD50K — CC0", "“'80s Generic USA Station wagon”, “Old Chevy van” — DanielZhabotinsky, CC BY 4.0", "“RUSTY TRUCK” — randombug, CC BY 4.0", "“Tent” — Tactical_Beard, CC BY 4.0", "“Tent” — alexxx_xarchenko, CC BY 4.0", "Overpass — Red Hat, SIL OFL 1.1", "Godot Engine — MIT", "Voices: ElevenLabs, VoxCPM2 (Apache 2.0), Chatterbox Uzbek (MIT)"]:
		add.call(l, 24, font, Color(0.91, 0.89, 0.83, 0.8))
	add.call(Loc.t("cr_thanks"), 34, bold, CREAM, 120)
	await get_tree().process_frame
	await get_tree().process_frame
	var h := _root.size.y
	box.position.y = h * 0.42
	_credits.modulate.a = 0.0
	var tw := _credits.create_tween()
	tw.tween_property(_credits, "modulate:a", 1.0, 1.5)
	tw.tween_interval(2.0)
	tw.tween_property(box, "position:y", h * 0.45 - box.size.y, 46.0)
	tw.tween_interval(3.0)
	tw.tween_property(_credits, "modulate:a", 0.0, 2.0)
	tw.tween_callback(func() -> void:
		_credits.queue_free()
		done.call())
