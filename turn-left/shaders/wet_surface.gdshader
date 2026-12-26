shader_type spatial;
render_mode blend_mix, depth_draw_never, diffuse_burley, specular_schlick_ggx, shadows_disabled;
// Кровь: накладка поверх стен и пола. Свежая блестит, старая матовая и бурая.
uniform sampler2D mask : source_color, filter_linear_mipmap, repeat_disable;
uniform float fresh = 0.6;
uniform float strength = 1.0;

void fragment() {
	vec4 t = texture(mask, UV);
	float thick = t.r;
	vec3 old = mix(vec3(0.05, 0.022, 0.012), vec3(0.022, 0.009, 0.006), thick);
	vec3 neu = mix(vec3(0.17, 0.006, 0.006), vec3(0.055, 0.002, 0.003), thick);
	ALBEDO = mix(old, neu, fresh) * (OUTPUT_IS_SRGB ? 3.2 : 1.0);   // в OpenGL фонарь слабее — без поправки кровь чернеет
	float h = t.r;
	NORMAL = normalize(NORMAL - (TANGENT * dFdx(h) - BINORMAL * dFdy(h)) * 1.6);
	ROUGHNESS = mix(0.82, 0.1 + 0.25 * (1.0 - thick), fresh);
	SPECULAR = 0.55;
	ALPHA = clamp(t.a * strength, 0.0, 1.0);
}
