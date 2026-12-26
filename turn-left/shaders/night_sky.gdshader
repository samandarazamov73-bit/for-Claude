shader_type sky;
render_mode use_quarter_res_pass;
// Ночное небо по замерам лунных HDRI Poly Haven: у зенита ~(0.024, 0.028, 0.043), у горизонта почти нейтральное.
uniform vec3 zenith : source_color = vec3(0.10, 0.125, 0.19);
uniform vec3 horizon : source_color = vec3(0.15, 0.17, 0.215);
uniform vec3 moon_dir = vec3(0.35, 0.62, -0.7);
uniform float energy = 1.0;
uniform float cloud = 0.55;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

float hash(vec3 p) { p = fract(p * 0.3183099 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }

void sky() {
	vec3 d = EYEDIR;
	float h = clamp(d.y, 0.0, 1.0);
	vec3 c = mix(horizon, zenith, pow(h, 0.55));
	vec3 m = normalize(moon_dir);
	float md = max(dot(d, m), 0.0);
	float cl = 0.0;
	if (AT_QUARTER_RES_PASS || AT_CUBEMAP_PASS) {
		vec2 uv = d.xz / (h + 0.22);
		float a = texture(noise_tex, uv * 0.09 + TIME * 0.0006).r;
		float b = texture(noise_tex, uv * 0.23 - TIME * 0.0009).g;
		cl = smoothstep(0.42, 0.78, a * 0.68 + b * 0.36) * cloud;
		COLOR = vec3(cl);
		if (AT_CUBEMAP_PASS) { COLOR = (c + vec3(0.6, 0.7, 0.9) * pow(md, 24.0) * 0.12) * energy; }
	} else {
		cl = QUARTER_RES_COLOR.r;
		vec3 g = floor(d * 190.0);
		float s = step(0.9982, hash(g)) * smoothstep(0.06, 0.35, h);
		c += vec3(0.75, 0.82, 1.0) * s * hash(g + 3.7) * 0.42 * (1.0 - cl);
		c = mix(c, c * 0.55 + vec3(0.5, 0.58, 0.72) * (0.05 + 0.5 * pow(md, 10.0)), cl);
		c += vec3(0.62, 0.7, 0.88) * (pow(md, 220.0) * 0.55 + pow(md, 18.0) * 0.1) * (1.0 - cl * 0.5);
		float disc = smoothstep(0.99972, 0.9998, md);
		float crater = texture(noise_tex, d.xy * 7.0).r;
		c = mix(c, vec3(1.9, 1.95, 2.0) * (0.62 + 0.55 * crater), disc * (1.0 - cl * 0.75));
		COLOR = c * energy;
	}
}
