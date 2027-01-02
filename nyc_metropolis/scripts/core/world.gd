class_name World
extends Node3D
## Root of the one continuous New York world. Owns the clock and wires the managers together.

const SIGNAL_CYCLE := 64.0
const TIME_WRAP := 3840.0

var data: CityData
var mats: CityMaterials
var quality := Quality.new()
var net: RoadNetwork
var env: CityEnvironment
var streamer: CityStreamer
var traffic: TrafficManager
var people: PedestrianManager
var vessels: VesselManager
var life: StreetLife
var camera: AerialCamera
var audio: AmbientAudio
var hud: Hud
var time := 0.0
var paused := false
var focus := Vector3.ZERO              ## point on the ground the viewer is interested in; simulation concentrates here
var focus_radius := 800.0
var rush := 0.0:                       ## seconds of quick refilling left after a fast flight
	get: return rush if absf(time - _rush_at) < rush else 0.0
var _rush_at := -99.0

func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	data = CityData.new(); mats = CityMaterials.new(data); net = RoadNetwork.new(CityData.load_var("res://assets/data/network.dat"))
	env = _add(CityEnvironment.new()); camera = _add(AerialCamera.new()); streamer = _add(CityStreamer.new())
	traffic = _add(TrafficManager.new()); people = _add(PedestrianManager.new()); vessels = _add(VesselManager.new()); life = _add(StreetLife.new())
	audio = _add(AmbientAudio.new()); hud = Hud.new(); add_child(hud)
	for n in [env, camera, streamer, traffic, people, vessels, life, audio, hud]: n.setup(self)
	quality.changed.connect(_apply_quality); _apply_quality(); _update_focus()
	traffic.prefill(); people.prefill()
	print("World ready in %d ms" % (Time.get_ticks_msec() - t0))
	var dev := DevTools.new(); add_child(dev); dev.setup(self)

func _add(n: Node3D) -> Node3D:
	n.name = n.get_script().get_global_name(); add_child(n); return n

func _process(dt: float) -> void:
	dt = minf(dt, 0.1)
	_update_focus()
	quality.tick(dt, Engine.get_frames_per_second())
	if paused: return
	time = fmod(time + dt, TIME_WRAP)
	RenderingServer.global_shader_parameter_set("city_time", time)
	traffic.step(dt); people.step(dt); vessels.step(dt); life.step(dt)

func _update_focus() -> void:
	var p := camera.global_position; RenderingServer.global_shader_parameter_set("city_eye", p); var f := -camera.global_basis.z; var alt := p.y - 2.6
	var reach := alt / maxf(0.08, -f.y) if f.y < 0.0 else 4000.0
	reach = clampf(reach, 0.0, minf(2200.0, 60.0 + alt * 2.5))          # near the horizon, stay with the streets below the viewer
	var q := p + f * reach
	var was := focus; focus = Vector3(clampf(q.x, data.district.position.x, data.district.end.x), 2.6, clampf(q.z, data.district.position.y, data.district.end.y))
	focus_radius = clampf(260.0 + alt * 1.9, 300.0, 2100.0)
	if was.distance_to(focus) > maxf(4.0, focus_radius * 0.01): rush = 2.5; _rush_at = time          # flying fast: fill the streets ahead before the viewer gets there

func set_night(n: float) -> void:
	env.set_night(n)

func _apply_quality() -> void:
	var q := quality.v; var vp := get_viewport()
	vp.scaling_3d_scale = q.render_scale
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.msaa_3d = Viewport.MSAA_2X if q.msaa else Viewport.MSAA_DISABLED
	vp.texture_mipmap_bias = q.texture
	mats.water.set_shader_parameter("quality", float(q.water))
	env.apply(q); streamer.apply(q); traffic.apply(q); people.apply(q)
