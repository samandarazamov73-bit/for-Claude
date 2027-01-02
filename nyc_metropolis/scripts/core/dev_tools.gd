class_name DevTools
extends Node
## Command line helpers, inert in normal play:
##   -- --shot=name:x,y,z,yaw,pitch,fov[:seconds]  (repeatable)  --out=dir  --preset=0..2  --night=0..1  --stats  --bench=seconds
var world: World

func setup(w: World) -> void:
	world = w; var shots: Array = []; var out := "user://"; var bench := 0.0; var stats := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="): shots.append(a.trim_prefix("--shot="))
		elif a.begins_with("--out="): out = a.trim_prefix("--out=")
		elif a.begins_with("--preset="): w.quality.apply_preset(int(a.trim_prefix("--preset=")))
		elif a.begins_with("--night="): w.set_night(float(a.trim_prefix("--night=")))
		elif a.begins_with("--bench="): bench = float(a.trim_prefix("--bench="))
		elif a == "--stats": stats = true
		elif a == "--settings": stats = true; w.hud.panel.visible = true
	if not shots.is_empty(): w.quality.auto = false; w.hud.visible = stats; w.hud.dbg_box.visible = stats; _shoot(shots, out)
	elif bench > 0.0: _bench(bench)

func _shoot(shots: Array, out: String) -> void:
	for s: String in shots:
		var p := s.split(":"); var v := p[1].split_floats(",")
		if v.size() >= 5: world.camera.jump(Vector3(v[0], v[1], v[2]), v[3], v[4], v[5] if v.size() > 5 else 49.0)
		else: world.camera.reset()
		world._update_focus(); world.traffic.prefill()
		for i in world.people.edge.size(): world.people.used[i] = 0
		world.people.alive = 0; world.people.prefill()
		var n := int((float(p[2]) if p.size() > 2 else 1.0) * 10.0)
		for i in n: world._process(0.1)
		get_viewport().disable_3d = true          # software renderers: do not draw frames nobody looks at
		var guard := 0; world.streamer._clock = 0.0
		while guard < 400 and (guard < 4 or not world.streamer.is_idle()): await get_tree().process_frame; guard += 1
		get_viewport().disable_3d = false
		for i in 2: await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out.path_join(p[0] + ".png")); print("shot ", p[0], " | ", world.hud.stats().replace("\n", " | "))
	get_tree().quit()

## Flies a fixed route and prints real frame-time statistics; run this on the target Mac.
func _bench(seconds: float) -> void:
	world.hud.visible = false; await get_tree().create_timer(3.0).timeout; var t := 0.0; var ms := PackedFloat32Array(); var path := Curve3D.new()
	for p: Vector3 in [AerialCamera.HERO_POS, Vector3(0, 420, 700), Vector3(330, 130, 60), Vector3(520, 60, -200), Vector3(900, 260, -420), Vector3(1450, 120, 60), Vector3(1200, 500, 500)]: path.add_point(p, Vector3(0, 0, 120), Vector3(0, 0, -120))
	var last := Time.get_ticks_usec()                       # wall clock: the engine caps its own delta at 133 ms
	while t < seconds:
		var a := path.sample_baked(path.get_baked_length() * t / seconds); world.camera.goal = a; world.camera.g_yaw = deg_to_rad(-10.9 - 25.0 * sin(t * 0.2)); world.camera.g_pitch = deg_to_rad(-22.0); await get_tree().process_frame; var now := Time.get_ticks_usec(); var d := (now - last) / 1000000.0; last = now; t += d; ms.append(d * 1000.0)
	ms.sort(); var n := ms.size(); var tot := 0.0
	for x in ms: tot += x
	print("BENCH frames=%d avg=%.1f fps median=%.1f ms p95=%.1f ms p99=%.1f ms worst=%.1f ms scale=%.2f auto_step=%d gpu=%s" % [n, 1000.0 * n / tot, ms[n / 2], ms[int(n * 0.95)], ms[int(n * 0.99)], ms[-1], world.quality.v.render_scale, world.quality.auto_step, RenderingServer.get_video_adapter_name()]); get_tree().quit()
