shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
uniform sampler2D noise_tex : filter_linear, repeat_enable;
uniform float level = 1.0;

void vertex() {
	vec3 to = INV_VIEW_MATRIX[3].xyz - MODEL_MATRIX[3].xyz;
	to.y = 0.0;
	vec3 f = normalize(to);
	vec3 r = vec3(f.z, 0.0, -f.x);
	VERTEX = r * VERTEX.x + vec3(0.0, VERTEX.y, 0.0);
}

void fragment() {
	vec2 uv = vec2(UV.x - 0.5, 1.0 - UV.y);
	float n = texture(noise_tex, vec2(uv.x * 0.9 + sin(TIME * 1.3) * 0.03, uv.y * 0.55 - TIME * 0.85)).r;
	float m = texture(noise_tex, vec2(uv.x * 1.9 + 0.3, uv.y * 1.2 - TIME * 1.5)).g;
	float w = (0.36 - uv.y * 0.36) * mix(0.6, 1.0, level);
	float x = uv.x + (n - 0.5) * 0.42 * uv.y;
	float body = 1.0 - smoothstep(w * 0.15, w, abs(x));
	float shape = body * smoothstep(0.02, 0.12, uv.y) * smoothstep(level * 1.05, 0.0, uv.y + (0.5 - m) * 0.55);
	vec3 c = mix(vec3(1.0, 0.13, 0.015), vec3(1.0, 0.62, 0.2), smoothstep(0.15, 0.75, shape));
	c = mix(c, vec3(1.0, 0.86, 0.55), smoothstep(0.7, 1.0, shape));
	ALBEDO = c * shape * 2.2;
	ALPHA = clamp(shape * 1.4, 0.0, 1.0);
}
