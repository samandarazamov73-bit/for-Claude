shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled, shadows_disabled;
// Дальние деревья: одна плоскость, повёрнутая к игроку. INSTANCE_CUSTOM.z — номер колонки атласа.
uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform float near_fade = 38.0;
uniform float fade_width = 6.0;
uniform float bright = 0.8;
global uniform vec3 viewer_pos;
varying float v_fade;
varying float v_col;

void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz;
	vec3 to = viewer_pos - o;
	to.y = 0.0;
	float d = length(to);
	v_fade = smoothstep(near_fade - fade_width, near_fade, d);
	vec3 f = to / max(d, 0.01);
	vec3 r = normalize(cross(vec3(0.0, 1.0, 0.0), f));
	vec2 q = VERTEX.xy;
	VERTEX = v_fade <= 0.001 ? vec3(0.0) : r * q.x + vec3(0.0, q.y, 0.0);
	NORMAL = normalize(f * 0.55 + vec3(0.0, 0.6, 0.0) + r * q.x * 0.12);
	v_col = floor(INSTANCE_CUSTOM.z * 4.0 + 0.01);
}

void fragment() {
	vec4 t = texture(atlas, vec2((v_col + UV.x * 0.98 + 0.01) * 0.25, UV.y));
	float dith = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	ALBEDO = t.rgb * bright;
	ALPHA = t.a * step(dith, v_fade);
	ALPHA_SCISSOR_THRESHOLD = 0.4;
	ROUGHNESS = 1.0;
	BACKLIGHT = ALBEDO * 0.25;
}
