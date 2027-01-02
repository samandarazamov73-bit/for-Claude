class_name CityEnvironment
extends Node3D
## Golden-hour sun, sky, haze and water, prepared for a later day/night cycle through set_night().

const SUN_AZ := 238.0
const SUN_EL := 24.0
const SUN_COLOR := Color(1.0, 0.80, 0.58)
const SUN_ENERGY := 4.1
const AMBIENT := 0.62
const EXPOSURE := 0.78
const PANO_SUN_U := 0.6092                ## column of the sun in the sky panorama
var world: World
var sun: DirectionalLight3D
var we: WorldEnvironment
var night := 0.0
var clouds: MeshInstance3D
var water: MeshInstance3D

func setup(w: World) -> void:
	world = w
	sun = DirectionalLight3D.new(); add_child(sun)
	sun.rotation_degrees = Vector3(-SUN_EL, -SUN_AZ + 180.0 + 180.0, 0.0)
	# a light shines along its -Z: aim it from the sun towards the city
	var a := deg_to_rad(SUN_AZ); var e := deg_to_rad(SUN_EL); var to_sun := Vector3(sin(a) * cos(e), sin(e), -cos(a) * cos(e))
	sun.look_at_from_position(to_sun * 100.0, Vector3.ZERO)
	sun.light_color = SUN_COLOR; sun.light_energy = SUN_ENERGY; sun.light_angular_distance = 0.5
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS; sun.directional_shadow_max_distance = 190.0; sun.shadow_bias = 0.06; sun.shadow_normal_bias = 1.2; sun.directional_shadow_fade_start = 0.75
	var env := Environment.new(); var sky := Sky.new(); var sm := world.mats.sky
	world.mats.building.set_shader_parameter("yaw", PANO_SUN_U - (wrapf(SUN_AZ, -180.0, 180.0) / 360.0 + 0.5)); world.mats.building.set_shader_parameter("to_sun", to_sun)
	sm.set_shader_parameter("yaw", PANO_SUN_U - (wrapf(SUN_AZ, -180.0, 180.0) / 360.0 + 0.5))
	sky.sky_material = sm; sky.radiance_size = Sky.RADIANCE_SIZE_128; sky.process_mode = Sky.PROCESS_MODE_QUALITY
	env.background_mode = Environment.BG_SKY; env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY; env.ambient_light_energy = AMBIENT; env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES; env.tonemap_exposure = EXPOSURE; env.tonemap_white = 7.0
	env.fog_enabled = true; env.fog_mode = Environment.FOG_MODE_EXPONENTIAL; env.fog_density = 0.000060; env.fog_light_color = Color(0.46, 0.55, 0.70); env.fog_light_energy = 0.74; env.fog_sun_scatter = 0.10; env.fog_aerial_perspective = 0.35; env.fog_sky_affect = 0.0
	env.adjustment_enabled = true; env.adjustment_contrast = 1.17; env.adjustment_saturation = 0.89
	if RenderingServer.get_current_rendering_method() == "gl_compatibility": env.ambient_light_energy = 0.85; env.adjustment_contrast = 1.06        # it gathers a little less sky light
	env.glow_enabled = false; env.glow_intensity = 0.35; env.glow_bloom = 0.02; env.glow_hdr_threshold = 1.4
	we = WorldEnvironment.new(); we.environment = env; add_child(we)
	water = MeshInstance3D.new(); var pm := PlaneMesh.new(); pm.size = Vector2(90000, 90000); pm.subdivide_width = 24; pm.subdivide_depth = 24; water.mesh = pm; water.material_override = world.mats.water; water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; water.position = Vector3(0, 0, -4000); add_child(water)
	clouds = MeshInstance3D.new(); var cm := PlaneMesh.new(); cm.size = Vector2(70000, 70000); cm.subdivide_width = 8; cm.subdivide_depth = 8; clouds.mesh = cm; clouds.material_override = world.mats.clouds; clouds.position.y = 3400.0; clouds.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(clouds)

func apply(q: Dictionary) -> void:
	sun.shadow_enabled = q.shadows > 0
	sun.directional_shadow_max_distance = 130.0 if q.shadows == 1 else 220.0
	for m in [world.mats.tree, world.mats.ground]: m.set_shader_parameter("canopy_from", 0.0 if q.shadows == 0 else sun.directional_shadow_max_distance * 0.9)
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL if q.shadows == 1 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	RenderingServer.directional_shadow_atlas_set_size(1536 if q.shadows == 1 else 2048, true)
	world.mats.building.set_shader_parameter("reflections", float(q.atmosphere > 0))
	clouds.visible = q.atmosphere > 0; we.environment.glow_enabled = q.atmosphere > 0

## 0 = golden hour (the finished look). 1 = preview of the night lighting hooks: windows, lamps, headlights.
func set_night(n: float) -> void:
	night = clampf(n, 0.0, 1.0); var e := we.environment
	RenderingServer.global_shader_parameter_set("city_night", night); world.mats.sky.set_shader_parameter("night", night)
	sun.light_energy = lerpf(SUN_ENERGY, 0.16, night); sun.light_color = SUN_COLOR.lerp(Color(0.55, 0.68, 1.0), night)
	e.fog_light_color = Color(0.46, 0.55, 0.70).lerp(Color(0.07, 0.065, 0.085), night)

## The eye opens up in the shade between the buildings; in sunlight and from the air the calibrated look stays.
var _eye := 0.0
func _process(dt: float) -> void:
	if world == null or world.camera == null or not world.camera.is_inside_tree(): return
	var c := world.camera.global_position; var f := -world.camera.global_basis.z; var to_sun := sun.global_basis.z; var shade := 0.0; var d := world.data
	if c.y < 70.0:
		for k in 4:
			var p := Vector3(c.x + f.x * k * 9.0, minf(c.y, 4.5), c.z + f.z * k * 9.0)
			for j in range(1, 26):
				var q := p + to_sun * j * 7.0
				if d.height(q.x, q.z) > q.y: shade += 0.25; break
	_eye = lerpf(_eye, shade * (1.0 - smoothstep(10.0, 60.0, c.y)), 1.0 if _eye == 0.0 else 1.0 - exp(-dt * 1.5))
	we.environment.tonemap_exposure = lerpf(EXPOSURE * (1.0 + 0.5 * _eye), 1.25, night)
