class_name GameMenu
extends Control
## Главное меню, пауза и настройки. Один экран, разные страницы; всё строится кодом и переводится на лету.

signal start_requested(scene: int)
signal resumed
signal restart_requested
signal menu_requested

var paused_mode := false
var _page := "main"
var _box: VBoxContainer
var _head: VBoxContainer
var _bg: ColorRect


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	_bg = ColorRect.new()
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg)
	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	col.offset_left = 110
	col.offset_right = 900
	col.offset_top = 70
	col.offset_bottom = -60
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 34)
	add_child(col)
	_head = VBoxContainer.new()
	_head.add_theme_constant_override("separation", -2)
	col.add_child(_head)
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 6)
	col.add_child(_box)
	Loc.language_changed.connect(func() -> void:
		if visible:
			show_page(_page))


func open(is_pause: bool) -> void:
	paused_mode = is_pause
	_bg.color = Color(0.02, 0.025, 0.035, 0.78 if is_pause else 0.18)
	visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	show_page("main")


func close() -> void:
	visible = false


func show_page(p: String) -> void:
	_page = p
	for c in _box.get_children():
		c.queue_free()
	for c in _head.get_children():
		c.queue_free()
	if paused_mode:
		_head.add_child(Hud._label(52, Hud.heavy))
		_head.get_child(-1).text = Loc.t("paused") if p == "main" else Loc.t(p)
	elif p == "main":
		var tag: Label = Hud._label(26, Hud.font, Hud.AMBER)
		tag.text = Loc.t("tagline")
		_head.add_child(tag)
		var t: Label = Hud._label(92, Hud.heavy)
		t.text = Loc.t("title").replace(" ", "\n")
		t.add_theme_constant_override("line_spacing", -22)
		_head.add_child(t)
	else:
		var h: Label = Hud._label(52, Hud.heavy)
		h.text = Loc.t(p)
		_head.add_child(h)
	match p:
		"main":
			if paused_mode:
				_button("resume", func() -> void: resumed.emit())
				_button("restart_scene", func() -> void: restart_requested.emit())
				_button("settings", func() -> void: show_page("settings"))
				_button("to_menu", func() -> void: menu_requested.emit())
			else:
				if Settings.progress > 0:
					_button("continue", func() -> void: start_requested.emit(Settings.progress))
				_button("new_game", func() -> void: start_requested.emit(1))
				if Settings.progress > 1:
					_button("chapters", func() -> void: show_page("chapters"))
				_button("settings", func() -> void: show_page("settings"))
				_langs()
				_button("quit", func() -> void: get_tree().quit())
		"chapters":
			for i in range(1, clampi(Settings.progress, 1, 10) + 1):
				_button("", func() -> void: start_requested.emit(i), "%d.  %s" % [i, Loc.t("sc%d" % i)], 26)
			_button("back", func() -> void: show_page("main"))
		"settings":
			_langs()
			_choice("quality", ["q0", "q1", "q2"])
			_toggle("adaptive")
			_toggle("fullscreen")
			_slider("volume", 0.0, 1.0)
			_slider("voice_volume", 0.0, 1.0)
			_slider("music_volume", 0.0, 1.0)
			_slider("sensitivity", 0.3, 2.5)
			_slider("subtitle_scale", 0.8, 1.6)
			_toggle("invert_y")
			_toggle("head_bob")
			_toggle("system_voice")
			_button("back", func() -> void: show_page("main"))
	_focus_first.call_deferred()


func _focus_first() -> void:
	for c in _box.get_children():
		if c is Button and not c.is_queued_for_deletion():
			c.grab_focus()
			return


func _button(key: String, f: Callable, text := "", px := 34) -> Button:
	var b := Button.new()
	b.text = text if text != "" else Loc.t(key)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_style(b, px)
	b.pressed.connect(func() -> void:
		Sfx.ui("ui_ok", -8.0)
		f.call())
	_box.add_child(b)
	return b


func _style(b: Button, px: int) -> void:
	b.add_theme_font_override("font", Hud.bold)
	b.add_theme_font_size_override("font_size", px)
	b.add_theme_color_override("font_color", Color(Hud.CREAM, 0.82))
	for s in ["font_hover_color", "font_focus_color", "font_hover_pressed_color", "font_pressed_color"]:
		b.add_theme_color_override(s, Hud.DARK)
	var none := StyleBoxEmpty.new()
	none.content_margin_left = 0
	none.content_margin_right = 14
	none.content_margin_top = 3
	none.content_margin_bottom = 1
	var on := StyleBoxFlat.new()
	on.bg_color = Hud.AMBER
	on.set_corner_radius_all(5)
	on.content_margin_left = 14
	on.content_margin_right = 14
	on.content_margin_top = 3
	on.content_margin_bottom = 1
	b.add_theme_stylebox_override("normal", none)
	for s in ["hover", "pressed", "hover_pressed"]:
		b.add_theme_stylebox_override(s, on)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.focus_entered.connect(func() -> void:
		b.add_theme_stylebox_override("normal", on)
		b.add_theme_color_override("font_color", Hud.DARK)
		Sfx.ui("ui_click", -14.0))
	b.focus_exited.connect(func() -> void:
		b.add_theme_stylebox_override("normal", none)
		b.add_theme_color_override("font_color", Color(Hud.CREAM, 0.82)))
	b.mouse_entered.connect(func() -> void: b.grab_focus())


func _row(key: String) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 18)
	var l: Label = Hud._label(23, Hud.font)
	l.text = Loc.t(key)
	l.custom_minimum_size.x = 400
	r.add_child(l)
	_box.add_child(r)
	return r


func _langs() -> void:
	var r := _row("language")
	for l: String in ["ru", "uz", "en"]:
		var b := Button.new()
		b.text = {"ru": "Русский", "uz": "Oʻzbekcha", "en": "English"}[l]
		_style(b, 23)
		if Settings.language == l:
			b.add_theme_color_override("font_color", Hud.AMBER)
		b.pressed.connect(func() -> void: Loc.set_language(l))
		r.add_child(b)


func _choice(key: String, opts: Array) -> void:
	var r := _row(key)
	for i in opts.size():
		var b := Button.new()
		b.text = Loc.t(opts[i])
		_style(b, 23)
		if int(Settings.get(key)) == i:
			b.add_theme_color_override("font_color", Hud.AMBER)
		b.pressed.connect(func() -> void:
			Settings.set(key, i)
			Settings.save()
			Settings.apply()
			show_page(_page))
		r.add_child(b)


func _toggle(key: String) -> void:
	var r := _row(key)
	var b := Button.new()
	b.text = Loc.t("on" if Settings.get(key) else "off")
	_style(b, 23)
	b.pressed.connect(func() -> void:
		Settings.set(key, not Settings.get(key))
		b.text = Loc.t("on" if Settings.get(key) else "off")
		Settings.save()
		Settings.apply())
	r.add_child(b)


func _slider(key: String, a: float, z: float) -> void:
	var r := _row(key)
	var s := HSlider.new()
	s.min_value = a
	s.max_value = z
	s.step = 0.05
	s.value = Settings.get(key)
	s.custom_minimum_size = Vector2(240, 26)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var line := StyleBoxFlat.new()
	line.bg_color = Color(Hud.CREAM, 0.22)
	line.content_margin_top = 2
	line.content_margin_bottom = 2
	var fill := StyleBoxFlat.new()
	fill.bg_color = Hud.AMBER
	fill.content_margin_top = 2
	fill.content_margin_bottom = 2
	s.add_theme_stylebox_override("slider", line)
	s.add_theme_stylebox_override("grabber_area", fill)
	s.add_theme_stylebox_override("grabber_area_highlight", fill)
	s.value_changed.connect(func(v: float) -> void:
		Settings.set(key, v)
		Settings.save()
		Settings.apply())
	r.add_child(s)


func _unhandled_input(e: InputEvent) -> void:
	if visible and e.is_action_pressed("pause"):
		if _page != "main":
			show_page("main")
		elif paused_mode:
			resumed.emit()
		get_viewport().set_input_as_handled()
