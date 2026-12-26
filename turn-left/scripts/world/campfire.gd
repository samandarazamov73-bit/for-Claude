class_name Campfire
extends Node3D
## Костёр: кольцо камней, поленья, пламя-шейдер, искры, живой свет. level 0 — угли, 1 — горит.

var level: float:
	get:
		return _level
	set(v):
		if _tw:
			_tw.kill()              # прежнее разгорание не должно спорить с новой сценой
		_apply(v)
var _level := 0.0
var _light := OmniLight3D.new()
var _flame: MeshInstance3D
var _mat: ShaderMaterial
var _sparks: CPUParticles3D
var _smoke: CPUParticles3D
var _snd: AudioStreamPlayer3D
var _tw: Tween
var _coals: StandardMaterial3D
var _t := 0.0


func _ready() -> void:
	var ring := MeshInstance3D.new()
	ring.mesh = Mats.prop_mesh("stone_fire_pit")
	add_child(ring)
	var logs := Node3D.new()
	add_child(logs)
	_coals = StandardMaterial3D.new()
	_coals.albedo_color = Color(0.03, 0.025, 0.022)
	_coals.emission_enabled = true
	_coals.emission = Color(1.0, 0.22, 0.04)
	_coals.emission_texture = Mats.noise()
	_coals.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	_coals.roughness = 1.0
	for i in 6:
		var m := MeshInstance3D.new()
		var c := CylinderMesh.new()
		c.top_radius = 0.035
		c.bottom_radius = 0.05
		c.height = 0.62
		c.radial_segments = 7
		c.rings = 1
		c.material = _coals if i % 2 == 0 else Mats.pbr("pine_bark", 1.0, Color(0.35, 0.3, 0.28))
		m.mesh = c
		m.rotation = Vector3(0.95, TAU / 6.0 * i, 0)
		m.position = Vector3(sin(TAU / 6.0 * i) * 0.17, 0.2, cos(TAU / 6.0 * i) * 0.17)
		logs.add_child(m)
	_flame = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.95, 1.25)
	q.center_offset = Vector3(0, 0.56, 0)
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://shaders/flame.gdshader")
	_mat.set_shader_parameter("noise_tex", Mats.noise())
	q.material = _mat
	_flame.mesh = q
	_flame.position.y = 0.1
	_flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_flame)
	_light.light_color = Color(1.0, 0.56, 0.24)
	_light.omni_range = 11.0
	_light.omni_attenuation = 1.15
	_light.position = Vector3(0, 0.75, 0)
	_light.shadow_enabled = Settings.p("extra_lights")
	_light.shadow_bias = 0.05
	_light.shadow_blur = 1.5
	_light.omni_shadow_mode = OmniLight3D.SHADOW_CUBE if Settings.is_compat() else OmniLight3D.SHADOW_DUAL_PARABOLOID
	_light.light_volumetric_fog_energy = 0.7
	add_child(_light)
	_sparks = _particles(26, 1.9, Color(1.0, 0.5, 0.15) * 3.0, 0.012, 1.6)
	_smoke = _particles(12, 3.6, Color(0.3, 0.32, 0.36, 0.05), 0.9, 0.8)
	_snd = Sfx.loop("fire", self, -80.0, 0.0, 3.5)
	_apply(_level)


func _particles(n: int, life: float, c: Color, size: float, speed: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = n
	p.lifetime = life
	p.position.y = 0.35
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.2
	p.direction = Vector3.UP
	p.spread = 14.0
	p.initial_velocity_min = speed * 0.5
	p.initial_velocity_max = speed
	p.gravity = Vector3(0.12, 0.25, 0.05)
	p.randomness = 0.8
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.albedo_color = c
	if size > 0.1:
		m.albedo_texture = _soft()
		p.scale_amount_min = 0.5
		p.scale_amount_max = 1.5
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	q.material = m
	p.mesh = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	return p


static func _soft() -> GradientTexture2D:
	var g := Gradient.new()
	g.set_color(0, Color.WHITE)
	g.set_color(1, Color(1, 1, 1, 0))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.95, 0.5)
	return t


## Разгореться или прогореть до нужного уровня за time секунд.
func burn(to: float, time: float) -> void:
	if _tw:
		_tw.kill()
	_tw = create_tween()
	_tw.tween_method(_apply, _level, to, time)


func _apply(v: float) -> void:
	_level = v
	if _snd == null:
		return
	_mat.set_shader_parameter("level", level)
	_flame.visible = level > 0.06
	_sparks.emitting = level > 0.3
	_smoke.emitting = level > 0.1
	_coals.emission_energy_multiplier = 0.1 + level * 3.2 if level > 0.0 else 0.0
	_snd.volume_db = linear_to_db(maxf(level, 0.0001)) * 0.7 - 4.0


func _process(dt: float) -> void:
	_t += dt
	var f := 0.82 + 0.1 * sin(_t * 11.0) + 0.08 * sin(_t * 17.3 + 1.0) + 0.07 * sin(_t * 5.1 + 2.0)
	_light.light_energy = level * 2.6 * f
	_light.visible = level > 0.01
	_light.position = Vector3(sin(_t * 9.0) * 0.03, 0.72 + sin(_t * 7.0) * 0.03, cos(_t * 8.0) * 0.03)
