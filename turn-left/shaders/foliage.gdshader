shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, diffuse_lambert, specular_schlick_ggx;
// Хвоя, ветки, трава. COLOR.r — насколько качает ветер, COLOR.g — затенение, COLOR.b — разброс оттенка.
// Смена LOD — дизерингом по расстоянию до игрока (viewer_pos), поэтому «щелчков» не видно.
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0);
uniform float cutoff = 0.42;
uniform float near_fade = -1.0;
uniform float far_fade = 40.0;
uniform float fade_width = 5.0;
uniform float sway = 1.0;
uniform float rough = 0.62;
uniform float backlight = 0.35;
uniform bool plain_color = false;
global uniform vec3 viewer_pos;
global uniform float wind_strength;
varying float v_fade;
varying vec3 v_tint;
varying float v_ao;

void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz;
	float d = distance(o.xz, viewer_pos.xz);
	float a = 1.0 - smoothstep(far_fade - fade_width, far_fade, d);
	if (near_fade > 0.0) { a = min(a, smoothstep(near_fade - fade_width, near_fade, d)); }
	v_fade = a;
	vec4 c = plain_color ? vec4(UV.y < 0.98 ? 1.0 - UV.y : 0.0, 1.0, 0.5, 1.0) : COLOR;
	float t = TIME * (0.9 + wind_strength * 0.8);
	float ph = dot(o.xz, vec2(0.13, 0.21)) + VERTEX.y * 0.35;
	vec3 s = vec3(sin(t + ph) + 0.4 * sin(t * 2.7 + ph * 3.1), 0.35 * sin(t * 1.7 + ph * 2.0), cos(t * 0.8 + ph * 1.3));
	VERTEX += s * c.r * 0.075 * sway * wind_strength;
	if (a <= 0.001) { VERTEX = vec3(0.0); }
	v_ao = c.g;
	v_tint = mix(vec3(0.82, 0.9, 0.86), vec3(1.12, 1.04, 0.86), clamp(c.b * 0.5 + INSTANCE_CUSTOM.x * 0.6, 0.0, 1.0)) * mix(0.75, 1.15, INSTANCE_CUSTOM.y);
}

void fragment() {
	vec4 t = texture(albedo_tex, UV);
	float dith = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	ALBEDO = t.rgb * tint * v_tint * mix(0.45, 1.0, v_ao);
	ALPHA = t.a * step(dith, v_fade);
	ALPHA_SCISSOR_THRESHOLD = cutoff;
	NORMAL = normalize(FRONT_FACING ? NORMAL : -NORMAL);
	ROUGHNESS = rough;
	SPECULAR = 0.18;
	AO = v_ao;
	BACKLIGHT = ALBEDO * backlight;
}
