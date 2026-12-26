class_name NightEnv
extends Node3D
## Ночной свет: небо, луна, холодный рассеянный свет, туман. Пресеты берутся из Settings.

const MOON_DIR := Vector3(-0.42, 0.55, -0.72)

var env := Environment.new()
var moon := DirectionalLight3D.new()
var base_ambient := 0.30
var _sky: ShaderMaterial
var _fog_scale := 1.0


func _ready() -> void:
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	_sky = Mats.shader("night_sky", {"noise_tex": Mats.noise(), "moon_dir": MOON_DIR})
	var sky := Sky.new()
	sky.sky_material = _sky
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.36, 0.45, 0.66)
	env.ambient_light_energy = base_ambient
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.6
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.06
	env.adjustment_saturation = 0.92
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = Color(0.17, 0.205, 0.285)
	env.fog_light_energy = 0.55
	env.fog_sun_scatter = 0.12
	env.fog_sky_affect = 0.35
	env.fog_height = 1.5
	env.fog_height_density = 0.035
	moon.light_color = Color(0.62, 0.73, 1.0)
	moon.light_energy = 0.17
	moon.light_specular = 0.6
	moon.light_cull_mask = 1 | 4   # 2 — только интерьер дома
	moon.light_angular_distance = 0.6
	moon.light_volumetric_fog_energy = 0.8
	moon.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	moon.directional_shadow_max_distance = 32.0
	moon.shadow_blur = 1.6
	add_child(moon)
	moon.look_at_from_position(MOON_DIR * 50.0, Vector3.ZERO)
	apply()
	Settings.quality_applied.connect(apply)


func apply() -> void:
	var vol: bool = Settings.p("vol_fog") and not Settings.is_compat()
	env.volumetric_fog_enabled = vol
	env.volumetric_fog_density = 0.011 * _fog_scale
	env.volumetric_fog_albedo = Color(0.78, 0.84, 0.95)
	env.volumetric_fog_length = 56.0
	env.volumetric_fog_detail_spread = 1.6
	env.volumetric_fog_ambient_inject = 0.12
	env.volumetric_fog_anisotropy = 0.35
	env.volumetric_fog_gi_inject = 0.0
	env.volumetric_fog_temporal_reprojection_enabled = true
	env.volumetric_fog_sky_affect = 0.4
	env.fog_density = (0.013 if vol else 0.021) * _fog_scale
	env.ssao_enabled = Settings.p("ssao") and not Settings.is_compat()
	env.ssao_radius = 0.8
	env.ssao_intensity = 1.6
	env.glow_enabled = Settings.p("glow")
	env.glow_intensity = 0.55
	env.glow_bloom = 0.03
	env.glow_hdr_threshold = 1.1
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT if false else Environment.GLOW_BLEND_MODE_SCREEN
	moon.shadow_enabled = Settings.p("moon_shadow")


func fog(scale_to: float, time := 3.0) -> void:
	_fog_scale = scale_to
	var tw := create_tween().set_parallel()
	tw.tween_property(env, "volumetric_fog_density", 0.011 * scale_to, time)
	tw.tween_property(env, "fog_density", (0.013 if env.volumetric_fog_enabled else 0.021) * scale_to, time)


## Внутри дома рассеянный свет почти исчезает.
func indoor(on: bool, time := 0.8) -> void:
	var tw := create_tween().set_parallel()
	tw.tween_property(env, "ambient_light_energy", base_ambient * (0.6 if on else 1.0), time)
	tw.tween_property(env, "volumetric_fog_density", (0.013 if on else 0.011) * _fog_scale, time)
