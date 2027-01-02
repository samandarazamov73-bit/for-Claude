// Canopy shadows beyond the reach of the real-time shadow map (height above the street, 2.5 m/px).
uniform sampler2D tree_sun : filter_linear, repeat_disable;
uniform float canopy_from = 0.0;      // distance where the baked canopy shadow takes over
float canopy_light(vec3 wp, float d, float soft) {
	vec2 a = (wp.xz - near_rect.xy) * near_rect.zw; if (min(min(a.x, a.y), min(1.0 - a.x, 1.0 - a.y)) < 0.002) return 1.0;
	float h = textureLod(tree_sun, a, 0.0).r * 25.5 + 2.6;
	return mix(1.0, smoothstep(-soft, soft, wp.y + 0.4 - h), smoothstep(canopy_from * 0.75, canopy_from + 1.0, d));
}
