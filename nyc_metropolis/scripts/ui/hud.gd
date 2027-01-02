class_name Hud
extends CanvasLayer
## Settings menu (Tab / Esc), performance monitor (F3), help line (H).

var world: World; var panel: PanelContainer; var debug: Label; var dbg_box: PanelContainer; var help: Label; var widgets := {}; var preset_btn: OptionButton; var auto_btn: CheckButton; var _clock := 0.0; var _busy := false; var _worst := 0.0; var toast: Label; var _toast_t := 0.0
const FIELDS := [["render_scale", "Render scale", 0.5, 1.0, 0.05], ["shadows", "Shadow quality", 0, 2, 1], ["texture", "Texture bias (lower is sharper)", -0.5, 2.0, 0.1], ["lod0", "Detail distance (m)", 250, 1600, 50], ["props", "Prop distance", 0.4, 1.3, 0.05], ["vehicles", "Traffic", 0, 1000, 20], ["people", "Pedestrians", 0, 2000, 50], ["trees", "Vegetation", 0.2, 1.0, 0.05], ["water", "Water quality", 0, 1, 1], ["atmosphere", "Clouds and glow", 0, 1, 1], ["msaa", "Anti-aliasing", 0, 1, 1]]

func setup(w: World) -> void:
	world = w; var font := SystemFont.new(); font.font_names = PackedStringArray(["Avenir Next", "Helvetica Neue", "Inter", "Noto Sans", "sans-serif"]); var th := Theme.new(); th.default_font = font; th.default_font_size = 15
	var box := StyleBoxFlat.new(); box.bg_color = Color(0.055, 0.075, 0.10, 0.88); box.set_corner_radius_all(6); box.set_content_margin_all(18); th.set_stylebox("panel", "PanelContainer", box)
	var root := Control.new(); root.theme = th; root.set_anchors_preset(Control.PRESET_FULL_RECT); root.mouse_filter = Control.MOUSE_FILTER_IGNORE; add_child(root)
	help = Label.new(); help.text = "Drag to look   ·   Wheel zoom   ·   WASD move   ·   Q/E down/up   ·   Shift faster   ·   1–4 views   ·   5–9 fly to a place   ·   R reset   ·   Space pause   ·   Tab settings   ·   F3 stats   ·   H hide"; help.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE, Control.PRESET_MODE_MINSIZE, 14); help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; help.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8)); help.add_theme_constant_override("shadow_offset_y", 1); help.modulate.a = 0.85; root.add_child(help)
	toast = Label.new(); toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 24); toast.grow_horizontal = Control.GROW_DIRECTION_BOTH; toast.add_theme_font_size_override("font_size", 20); toast.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8)); root.add_child(toast)
	dbg_box = PanelContainer.new(); dbg_box.position = Vector2(14, 14); dbg_box.mouse_filter = Control.MOUSE_FILTER_IGNORE; dbg_box.visible = false; root.add_child(dbg_box); debug = Label.new(); debug.add_theme_font_size_override("font_size", 13); dbg_box.add_child(debug)
	panel = PanelContainer.new(); panel.visible = false; panel.custom_minimum_size = Vector2(430, 0); panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT, Control.PRESET_MODE_MINSIZE, 20); panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN; panel.grow_vertical = Control.GROW_DIRECTION_BOTH; root.add_child(panel)
	var col := VBoxContainer.new(); col.add_theme_constant_override("separation", 7); panel.add_child(col); var title := Label.new(); title.text = "Settings"; title.add_theme_font_size_override("font_size", 22); col.add_child(title)
	preset_btn = OptionButton.new(); for n in Quality.NAMES: preset_btn.add_item(n.capitalize())
	preset_btn.item_selected.connect(func(i: int) -> void: world.quality.apply_preset(i)); _row(col, "Quality preset", preset_btn)
	auto_btn = CheckButton.new(); auto_btn.button_pressed = true; auto_btn.toggled.connect(func(on: bool) -> void: world.quality.auto = on); _row(col, "Automatic performance mode", auto_btn)
	for f in FIELDS:
		var s := HSlider.new(); s.min_value = f[2]; s.max_value = f[3]; s.step = f[4]; s.custom_minimum_size = Vector2(170, 20); s.focus_mode = Control.FOCUS_NONE; widgets[f[0]] = s; s.value_changed.connect(func(x: float) -> void: if not _busy: world.quality.auto = false; world.quality.set_value(f[0], int(x) if f[4] is int and f[4] >= 1 else x)); _row(col, f[1], s)
	var vol := HSlider.new(); vol.max_value = 1.0; vol.step = 0.05; vol.value = 0.8; vol.custom_minimum_size = Vector2(170, 20); vol.value_changed.connect(func(x: float) -> void: world.audio.master = x); _row(col, "Sound volume", vol)
	var nt := HSlider.new(); nt.max_value = 1.0; nt.step = 0.05; nt.custom_minimum_size = Vector2(170, 20); nt.value_changed.connect(func(x: float) -> void: world.set_night(x)); _row(col, "Night preview (work in progress)", nt)
	var credit := Label.new(); credit.text = "Map data © OpenStreetMap contributors, Overture Maps Foundation (ODbL)"; credit.add_theme_font_size_override("font_size", 12); credit.modulate.a = 0.7; col.add_child(credit)
	world.quality.changed.connect(_sync); _sync()

func _row(col: VBoxContainer, text: String, c: Control) -> void:
	var r := HBoxContainer.new(); var l := Label.new(); l.text = text; l.size_flags_horizontal = Control.SIZE_EXPAND_FILL; r.add_child(l); r.add_child(c); col.add_child(r)

func _sync() -> void:
	_busy = true; preset_btn.selected = world.quality.preset; auto_btn.set_pressed_no_signal(world.quality.auto)
	for k in widgets: widgets[k].value = world.quality.v[k]
	_busy = false

func say(t: String) -> void: toast.text = t; _toast_t = 2.2

func _unhandled_key_input(ev: InputEvent) -> void:
	if not ev.pressed or ev.is_echo(): return
	match (ev as InputEventKey).keycode:
		KEY_TAB, KEY_ESCAPE: panel.visible = not panel.visible
		KEY_F3: dbg_box.visible = not dbg_box.visible
		KEY_H: help.visible = not help.visible
		KEY_SPACE: world.paused = not world.paused; say("Simulation paused" if world.paused else "Simulation running")
		KEY_1, KEY_2, KEY_3, KEY_4: say(AerialCamera.MODES[ev.keycode - KEY_1])
		KEY_5, KEY_6, KEY_7, KEY_8, KEY_9: say(AerialCamera.PLACES[ev.keycode - KEY_5][0])
		_: return
	get_viewport().set_input_as_handled()

func _process(dt: float) -> void:
	_worst = maxf(_worst, dt); _toast_t -= dt; toast.modulate.a = clampf(_toast_t, 0.0, 1.0); _clock -= dt
	if _clock > 0.0 or not dbg_box.visible: return
	_clock = 0.5; debug.text = stats(); _worst = 0.0

func stats() -> String:
	var vp := get_viewport().get_viewport_rid(); var q := world.quality; var t := world.traffic; var p := world.people; var draw := RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME); var tri := RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
	return "FPS  %d     frame  %.1f ms     worst  %.1f ms\nDraw calls  %d     triangles  %s k\nChunks  %d detailed / %d district / %d skyline tiles\nVehicles  %d  (%d stopped)\nPedestrians  %d  (%d waiting to cross)\nVessels  %d\nRender scale  %d %%     preset  %s%s\nDetail range  %d m     altitude  %d m\nVideo memory  %d MB     memory  %d MB\nRenderer  %s" % [Engine.get_frames_per_second(), 1000.0 / maxf(1.0, Engine.get_frames_per_second()), _worst * 1000.0, draw, String.num_uint64(tri / 1000), world.streamer.loaded, world.streamer.chunks.size(), world.streamer.far_tiles.size(), t.alive, t.stopped, p.alive, p.waiting, world.vessels.boats.size(), int(q.v.render_scale * 100), Quality.NAMES[q.preset], "  (auto -%d)" % q.auto_step if q.auto_step else "", q.v.lod0, world.camera.position.y, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, OS.get_static_memory_usage() / 1048576.0, RenderingServer.get_video_adapter_name()]
