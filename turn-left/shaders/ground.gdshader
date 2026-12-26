shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
// Земля: хвоя + листья + голая земля и колея. UV2.x — расстояние до оси колеи со знаком (м), UV2.y — вдоль неё.
// COLOR.rg — направление колеи, COLOR.b — модуль расстояния/8, COLOR.a — вытоптанность.
uniform sampler2D a_alb : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D a_nor : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D b_alb : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D b_nor : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D c_alb : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D c_nor : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D c_arm : filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float track_half = 1.55;
uniform float rut = 0.78;
uniform float wet = 0.7;
uniform float track_on = 1.0;
varying vec3 wpos;

void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

void fragment() {
	vec2 p = wpos.xz;
	vec3 n = texture(noise_tex, p * 0.021).rgb;
	float n2 = texture(noise_tex, p * 0.11).r;
	float leaves = smoothstep(0.42, 0.62, n.r + (n2 - 0.5) * 0.35);
	vec2 uv = p * 0.42;
	vec3 alb = mix(texture(a_alb, uv).rgb, texture(b_alb, uv * 0.83 + 0.37).rgb, leaves);
	vec3 nor = mix(texture(a_nor, uv).rgb, texture(b_nor, uv * 0.83 + 0.37).rgb, leaves);
	float d = abs(UV2.x);
	float near_path = track_on * step(COLOR.b, 0.6);
	float edge = d + (n2 - 0.5) * 1.1 + (n.g - 0.5) * 0.7;
	float track = near_path * (1.0 - smoothstep(track_half - 0.45, track_half + 0.45, edge));
	float grass_mid = near_path * (1.0 - smoothstep(0.12, 0.42, d + (n2 - 0.5) * 0.4)) * 0.75;
	float bare = clamp(max(track - grass_mid, COLOR.a * smoothstep(0.25, 0.7, n2 * 0.6 + COLOR.a * 0.55)), 0.0, 1.0);
	vec3 calb = texture(c_alb, p * 0.36).rgb;
	vec3 carm = texture(c_arm, p * 0.36).rgb;
	vec3 cnor = texture(c_nor, p * 0.36).rgb;
	// колеи: углубление с лужами
	float rd = (d - rut) / 0.24;
	float r = near_path * exp(-rd * rd) * smoothstep(0.1, 0.9, track + 0.3);
	float puddle = smoothstep(0.52, 0.66, n.b + r * 0.22 - (1.0 - r) * 0.5) * r * wet * 1.4;
	puddle = clamp(puddle, 0.0, 1.0);
	alb = mix(alb, calb * mix(vec3(0.86), vec3(0.5, 0.47, 0.45), r), bare);
	alb = mix(alb, alb * vec3(0.32, 0.33, 0.36), puddle);
	ALBEDO = alb * mix(0.86, 0.58, wet * 0.6) * (0.82 + 0.36 * n.g);
	nor = mix(nor, cnor, bare);
	nor = mix(nor, vec3(0.5, 0.5, 1.0), puddle * 0.94);
	vec2 dir = COLOR.rg * 2.0 - 1.0;
	float slope = -2.0 * rd / 0.24 * exp(-rd * rd) * 0.085 * near_path * sign(UV2.x) * (1.0 - puddle);
	vec2 side = vec2(-dir.y, dir.x);
	vec3 wn = normalize(vec3(side.x * slope, 1.0, side.y * slope));
	vec3 base = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	wn = normalize(vec3(base.x + wn.x, base.y, base.z + wn.z));
	vec3 tn = nor * 2.0 - 1.0;
	wn = normalize(wn + vec3(tn.x, 0.0, -tn.y) * 0.95);
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	float rough = mix(0.9, mix(carm.g, carm.g - 0.34, wet), bare);
	ROUGHNESS = clamp(mix(rough - wet * 0.12, 0.06, puddle), 0.05, 1.0);
	SPECULAR = mix(0.3, 0.6, max(puddle, bare * 0.6));
	AO = mix(1.0, carm.r, bare) * (1.0 - r * 0.25 * (1.0 - puddle));
}
