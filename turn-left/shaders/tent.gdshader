shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
// Ткань палатки: свет фар снаружи просвечивает внутрь, и на ней видны настоящие тени тех, кто стоит между.
uniform sampler2D alb_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D nor_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform bool use_tex = false;
uniform vec3 color : source_color = vec3(0.12, 0.2, 0.3);
uniform float through = 0.9;
uniform float flap = 0.0;
uniform float lining = 0.0; // 1 — вид изнутри: дуги, швы, молния
global uniform float wind_strength;
varying vec3 lp;

void vertex() {
	lp = VERTEX;
	float k = smoothstep(0.1, 1.2, VERTEX.y);
	VERTEX += NORMAL * (sin(TIME * 2.1 + VERTEX.x * 3.0 + VERTEX.z * 2.0) * 0.006 * wind_strength + flap * 0.035 * sin(TIME * 23.0 + VERTEX.x * 5.0 + VERTEX.y * 4.0)) * k;
}

void fragment() {
	vec3 a = use_tex ? texture(alb_tex, UV).rgb : color;
	float weave = 0.93 + 0.07 * sin(UV.x * 900.0) * sin(UV.y * 900.0);
	if (lining > 0.5) {
		float s = abs(fract(UV.x * 4.0 + 0.5) - 0.5) * (1.0 - UV.y * 0.86);
		float pole = 1.0 - smoothstep(0.012, 0.02, s);
		float seam = 1.0 - smoothstep(0.004, 0.008, abs(fract(UV.x * 8.0) - 0.5) * (1.0 - UV.y * 0.86));
		float zipl = (1.0 - smoothstep(0.0015, 0.0035, abs(length((UV - vec2(0.31, 0.0)) * vec2(1.0, 0.24)) - 0.085)));
		float base = 1.0 - smoothstep(0.1, 0.115, UV.y);
		a *= 1.0 - 0.8 * max(pole, zipl) - 0.35 * seam - 0.45 * base;
		a *= 0.94 + 0.06 * sin(lp.x * 7.0 + lp.y * 3.0) * sin(lp.z * 6.0 - lp.y * 5.0);
	}
	ALBEDO = a * weave;
	if (use_tex) { NORMAL_MAP = texture(nor_tex, UV).rgb; }
	ROUGHNESS = 0.72;
	SPECULAR = 0.3;
	BACKLIGHT = a * through;
}
